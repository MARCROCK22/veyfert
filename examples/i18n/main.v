module main

import crypto.rand
import os
import sync
import time
import veyfert
import veyfert.discord

// A bot in several languages: each user sees the commands and the answers in the language of their
// Discord. Every language is a file with a `Texts`: english.v, spanish.v and french.v. A language that
// forgets a text does not compile.
//
// Run it from the folder that contains veyfert:
//   DISCORD_TOKEN=... GUILD_ID=... v -path "@vlib|@vmodules|$PWD" run veyfert/examples/i18n
// Change the language in Discord's settings to see it change.

// Texts are all the texts of the bot. Those with values in them are functions.
struct Texts {
	// The commands, as Discord shows them.
	coin veyfert.CommandText @[required]
	wave veyfert.CommandText @[required]
	// The answers.
	won        string                             @[required]
	lost       string                             @[required]
	heads      string                             @[required]
	tails      string                             @[required]
	streak     fn (wins int) string               @[required] // with its plural
	waves      fn (from string, to string) string @[required]
	wait       fn (seconds string) string         @[required]
	went_wrong string @[required]
}

enum Side {
	heads
	tails
}

// Streaks counts the games won in a row, by user. Commands run on several threads, so a mutex guards
// it.
@[heap]
struct Streaks {
mut:
	mu   &sync.Mutex = sync.new_mutex()
	wins map[string]int
}

// play counts a game and returns the wins in a row.
fn (mut s Streaks) play(user_id string, won bool) int {
	s.mu.lock()
	defer {
		s.mu.unlock()
	}
	s.wins[user_id] = if won { s.wins[user_id] + 1 } else { 0 }
	return s.wins[user_id]
}

@[veyfert.Declare(name: 'coin', description: 'Guess how a coin lands')]
@[veyfert.Locale('coin')]
struct FlipCoin {
	langs   &veyfert.Langs[Texts]
	streaks &Streaks
mut:
	limit veyfert.Cooldown = veyfert.cooldown(5, 30 * time.second)
	side  Side @[veyfert.Desc: 'Heads or tails']
}

fn (f FlipCoin) run(mut ctx veyfert.CommandContext) ! {
	t := f.langs.of(ctx.interaction) // the texts in the language of the user
	landed := if rand.int_u64(2)! == 0 { Side.heads } else { Side.tails }
	name := if landed == .heads { t.heads } else { t.tails }
	mut streaks := f.streaks
	wins := streaks.play(ctx.author().id.str(), landed == f.side)
	result := if wins > 0 { '${t.won} ${t.streak(wins)}' } else { t.lost }
	ctx.write(content: '🪙 **${name}**. ${result}')!
}

@[veyfert.Declare(name: 'wave', description: 'Waves at someone')]
@[veyfert.Locale('wave')]
struct Wave {
	langs &veyfert.Langs[Texts]
mut:
	user discord.User @[veyfert.Desc: 'At whom']
}

fn (w Wave) run(mut ctx veyfert.CommandContext) ! {
	t := w.langs.of(ctx.interaction)
	ctx.write(content: '👋 ${t.waves(ctx.author().mention(), w.user.mention())}')!
}

fn main() {
	mut bot := veyfert.new_client(token: os.getenv('DISCORD_TOKEN'))
	add_commands(mut bot)
	guild_id := os.getenv('GUILD_ID')
	bot.upload_commands(
		guild_id:   if guild_id != '' { discord.Snowflake.parse(guild_id)! } else { none }
		cache_path: '.veyfert/i18n.json'
	)!
	bot.run()!
}

fn add_commands(mut bot veyfert.Client) {
	mut langs := &veyfert.Langs[Texts]{}
	langs.add('en-US', english) // also for the languages that the bot does not have
	langs.add('es-ES', spanish)
	langs.alias('es-419', 'es-ES') // the Spanish of Latin America
	langs.add('fr', french)
	bot.commands.add(FlipCoin{
		langs:   langs
		streaks: &Streaks{}
	})
	bot.commands.add(Wave{
		langs: langs
	})
	bot.commands.localize(*langs) // after adding the commands, before uploading them
	// What the bot says on its own is translated too: a guard's denial has a key and its values.
	bot.commands.defaults.on_guard_stop = fn [langs] (mut ctx veyfert.CommandContext, stop veyfert.GuardStop) ! {
		t := langs.of(ctx.interaction)
		text := if stop.key == 'cooldown' { t.wait(stop.args['seconds']) } else { stop.reason }
		ctx.write(content: text, ephemeral: true)!
	}
	bot.commands.defaults.on_run_error = fn [langs] (mut ctx veyfert.CommandContext, failure IError) ! {
		ctx.client.logger.error('/${ctx.path}: ${failure}')
		ctx.reply_error(content: langs.of(ctx.interaction).went_wrong)!
	}
}
