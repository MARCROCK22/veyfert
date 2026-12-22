module main

import crypto.rand
import json2
import os
import sync
import time
import veyfert
import veyfert.discord
import veyfert.formatter

// An economy bot: /daily and /work earn coins, /pay gives them to someone, /balance shows them and
// /leaderboard the richest. The coins are the same in every server of the bot, and they are kept in
// a JSON file together with the cooldowns, so a restart does not let anyone claim twice.
//
// Run it from the folder that contains veyfert:
//   DISCORD_TOKEN=... GUILD_ID=... v -path "@vlib|@vmodules|$PWD" run veyfert/examples/economy
// ECONOMY_FILE chooses the file (economy.json by default).

const daily_coins = 200

struct Account {
mut:
	name  string // for the leaderboard: the owner may not be in the server that asks
	coins int
}

// Bank holds every account. Commands run on several threads, so a mutex guards it, and every change
// is written to the file while it is held.
@[heap]
struct Bank {
	path string
mut:
	mu       &sync.Mutex = sync.new_mutex()
	accounts map[string]Account // by user ID
	uses     map[string][]i64   // by '<command>:<user ID>': when each use was, in Unix milliseconds
}

// Saved is what the file has.
struct Saved {
	accounts map[string]Account
	uses     map[string][]i64
}

fn load_bank(path string) !&Bank {
	saved := if os.exists(path) { json2.decode[Saved](os.read_file(path)!)! } else { Saved{} }
	return &Bank{
		path:     path
		accounts: saved.accounts.clone()
		uses:     saved.uses.clone()
	}
}

// save writes the file through a temporary one, so that a crash never leaves half of it. The caller
// holds the mutex.
fn (b &Bank) save() ! {
	os.write_file('${b.path}.tmp', json2.encode(Saved{ accounts: b.accounts, uses: b.uses }))!
	os.mv('${b.path}.tmp', b.path)!
}

fn (mut b Bank) coins(user discord.User) int {
	b.mu.lock()
	defer {
		b.mu.unlock()
	}
	return (b.accounts[user.id.str()] or { Account{} }).coins
}

// earn adds coins to an account and returns how many it has now.
fn (mut b Bank) earn(user discord.User, amount int) !int {
	b.mu.lock()
	defer {
		b.mu.unlock()
	}
	mut account := b.accounts[user.id.str()] or { Account{} }
	account.name = user.display_name()
	account.coins += amount
	b.accounts[user.id.str()] = account
	b.save()!
	return account.coins
}

// pay moves coins between two accounts, both at once: nobody can spend the same coins twice.
fn (mut b Bank) pay(from discord.User, to discord.User, amount int) ! {
	b.mu.lock()
	defer {
		b.mu.unlock()
	}
	mut payer := b.accounts[from.id.str()] or { Account{} }
	if payer.coins < amount {
		return error('You only have ${coins(payer.coins)}.')
	}
	mut payee := b.accounts[to.id.str()] or { Account{} }
	payer.coins -= amount
	payee.coins += amount
	payee.name = to.display_name()
	b.accounts[from.id.str()] = payer
	b.accounts[to.id.str()] = payee
	b.save()!
}

fn (mut b Bank) richest() []Account {
	b.mu.lock()
	mut list := b.accounts.values()
	b.mu.unlock()
	list.sort(a.coins > b.coins)
	return list.filter(it.coins > 0)#[..10]
}

// hit makes the bank a veyfert.CooldownStore: `cooldown_in` asks it before /daily and /work run.
fn (mut b Bank) hit(key string, uses int, per time.Duration) !veyfert.CooldownHit {
	b.mu.lock()
	defer {
		b.mu.unlock()
	}
	now := time.now().unix_milli()
	window := per.milliseconds()
	mut recent := (b.uses[key] or { []i64{} }).filter(now - it < window)
	if recent.len >= uses {
		return veyfert.CooldownHit{
			retry_after: (recent[0] + window - now) * time.millisecond
		}
	}
	recent << now
	b.uses[key] = recent
	b.save()!
	return veyfert.CooldownHit{
		allowed:   true
		remaining: uses - recent.len
	}
}

fn coins(n int) string {
	return if n == 1 { '🪙 1 coin' } else { '🪙 ${n} coins' }
}

@[veyfert.Declare(name: 'balance', description: 'Shows how many coins someone has')]
struct Balance {
	bank &Bank
mut:
	user ?discord.User @[veyfert.Desc: 'Whose; yours by default']
}

fn (c Balance) run(mut ctx veyfert.CommandContext) ! {
	mut bank := c.bank
	user := c.user or { ctx.author() }
	ctx.write(content: '**${user.display_name()}** has ${coins(bank.coins(user))}.')!
}

@[veyfert.Declare(name: 'daily', description: 'Gives you coins, once a day')]
struct Daily {
	bank &Bank
mut:
	limit veyfert.Cooldown // a guard: it runs before `run`
}

fn (d Daily) run(mut ctx veyfert.CommandContext) ! {
	mut bank := d.bank
	total := bank.earn(ctx.author(), daily_coins)!
	ctx.write(content: '📅 Here are your ${coins(daily_coins)}. You have ${coins(total)} now.')!
}

const jobs = ['You delivered pizzas on a unicycle', 'You untangled a drawer of cables',
	'You walked eleven dogs at once', 'You reviewed a 4,000-line pull request',
	'You sold lemonade in the rain']

@[veyfert.Declare(name: 'work', description: 'Earns some coins, once an hour')]
struct Work {
	bank &Bank
mut:
	limit veyfert.Cooldown
}

fn (w Work) run(mut ctx veyfert.CommandContext) ! {
	mut bank := w.bank
	// crypto.rand is safe from several threads, unlike the default generator.
	amount := 20 + int(rand.int_u64(61)!)
	job := jobs[int(rand.int_u64(u64(jobs.len))!)]
	total := bank.earn(ctx.author(), amount)!
	ctx.write(content: '💼 ${job} and earned ${coins(amount)}. You have ${coins(total)} now.')!
}

@[veyfert.Declare(name: 'pay', description: 'Gives some of your coins to someone')]
struct Pay {
	bank &Bank
mut:
	user   discord.User @[veyfert.Desc: 'Who gets them']
	amount int          @[veyfert.Desc: 'How many'; veyfert.Max: 1000000; veyfert.Min: 1]
}

fn (p Pay) run(mut ctx veyfert.CommandContext) ! {
	author := ctx.author()
	if p.user.id == author.id || p.user.bot {
		ctx.write(content: 'Pick another person to pay.', ephemeral: true)!
		return
	}
	mut bank := p.bank
	bank.pay(author, p.user, p.amount) or {
		ctx.write(content: err.msg(), ephemeral: true)!
		return
	}
	ctx.write(
		content:          '${author.mention()} gave ${coins(p.amount)} to ${p.user.mention()}.'
		allowed_mentions: discord.AllowedMentions{
			users: [p.user.id]
		}
	)!
}

@[veyfert.Declare(name: 'leaderboard', description: 'The people with the most coins')]
struct Leaderboard {
	bank &Bank
}

fn (l Leaderboard) run(mut ctx veyfert.CommandContext) ! {
	mut bank := l.bank
	medals := ['🥇', '🥈', '🥉']
	mut lines := []string{}
	for i, account in bank.richest() {
		lines << '${medals[i] or { '**${i + 1}.**' }} ${account.name}: ${coins(account.coins)}'
	}
	ctx.write(
		embeds: [
			discord.Embed{
				title:       'The richest'
				description: if lines.len > 0 {
					lines.join('\n')
				} else {
					'Nobody has coins yet. Try /daily.'
				}
				color:       discord.colors.gold
			},
		]
	)!
}

fn main() {
	path := os.getenv_opt('ECONOMY_FILE') or { 'economy.json' }
	bank := load_bank(path) or { panic('cannot read ${path}: ${err}') }
	mut bot := veyfert.new_client(token: os.getenv('DISCORD_TOKEN'))
	add_commands(mut bot, bank)
	guild_id := os.getenv('GUILD_ID')
	bot.upload_commands(
		guild_id:   if guild_id != '' { discord.Snowflake.parse(guild_id)! } else { none }
		cache_path: '.veyfert/economy.json'
	)!
	bot.run()!
}

fn add_commands(mut bot veyfert.Client, bank &Bank) {
	bot.commands.add(Balance{
		bank: bank
	})
	bot.commands.add(Daily{
		bank:  bank
		limit: veyfert.cooldown_in(bank, 'daily', 1, 24 * time.hour)
	})
	bot.commands.add(Work{
		bank:  bank
		limit: veyfert.cooldown_in(bank, 'work', 1, time.hour)
	})
	bot.commands.add(Pay{
		bank: bank
	})
	bot.commands.add(Leaderboard{
		bank: bank
	})
	// The cooldown's own text counts seconds; a timestamp reads better when a day is left.
	bot.commands.defaults.on_guard_stop = fn (mut ctx veyfert.CommandContext, stop veyfert.GuardStop) ! {
		mut text := stop.reason
		if stop.key == 'cooldown' {
			at := time.now().add(stop.args['seconds'].i64() * time.second)
			text = '⏳ You can do that again ${formatter.timestamp(at, .relative)}.'
		}
		if text != '' {
			ctx.write(content: text, ephemeral: true)!
		}
	}
}
