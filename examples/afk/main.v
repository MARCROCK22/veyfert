module main

import os
import sync
import time
import veyfert
import veyfert.discord
import veyfert.formatter

// An AFK bot: /afk says that you are away. Whoever mentions you is told so, and why; your next
// message ends it and says how many times you were mentioned.
//
// Run it from the folder that contains veyfert:
//   DISCORD_TOKEN=... GUILD_ID=... v -path "@vlib|@vmodules|$PWD" run veyfert/examples/afk
// It needs no privileged intents: Discord says whom a message mentions even without its text.

struct Away {
	reason string
	since  time.Time
mut:
	mentions int
}

// Afk holds who is away, in memory: a restart brings everyone back. Listeners and commands run on
// several threads, so a mutex guards it.
@[heap]
struct Afk {
mut:
	mu   &sync.Mutex = sync.new_mutex()
	list map[string]Away // by '<guild ID>:<user ID>'
}

fn (mut a Afk) leave(key string, reason string) {
	a.mu.lock()
	a.list[key] = Away{
		reason: reason
		since:  time.now()
	}
	a.mu.unlock()
}

// back takes someone off the list, and returns their status if they were on it.
fn (mut a Afk) back(key string) ?Away {
	a.mu.lock()
	defer {
		a.mu.unlock()
	}
	status := a.list[key] or { return none }
	a.list.delete(key)
	return status
}

// mentioned counts a mention of someone who is away, and returns their status.
fn (mut a Afk) mentioned(key string) ?Away {
	a.mu.lock()
	defer {
		a.mu.unlock()
	}
	mut status := a.list[key] or { return none }
	status.mentions++
	a.list[key] = status
	return status
}

@[veyfert.Contexts('guild')]
@[veyfert.Declare(name: 'afk', description: 'Tells whoever mentions you that you are away')]
struct GoAway {
	afk &Afk
mut:
	reason ?string @[veyfert.Desc: 'Why, or until when'; veyfert.MaxLength: 200]
}

fn (g GoAway) run(mut ctx veyfert.CommandContext) ! {
	guild_id := ctx.guild_id() or { return }
	reason := g.reason or { 'no reason given' }
	mut afk := g.afk
	afk.leave('${guild_id}:${ctx.author().id}', reason)
	ctx.write(
		content:          '💤 ${ctx.author().mention()} is away: ${reason}'
		allowed_mentions: nobody
	)!
}

// nobody is who the bot's messages may ping: a reason with @everyone in it must not.
const nobody = discord.AllowedMentions{
	parse: []
}

fn heard(mut afk Afk, m discord.MessageCreate, mut c veyfert.Client) ! {
	guild_id := m.guild_id or { return }
	if m.author.bot {
		return
	}
	mut lines := []string{}
	if status := afk.back('${guild_id}:${m.author.id}') {
		times := if status.mentions == 1 { 'once' } else { '${status.mentions} times' }
		lines << '👋 Welcome back! You left ${formatter.timestamp(status.since, .relative)} and were mentioned ${times}.'
	}
	for user in m.mentions {
		if status := afk.mentioned('${guild_id}:${user.id}') {
			lines << '💤 **${user.display_name()}** left ${formatter.timestamp(status.since, .relative)}: ${status.reason}'
		}
	}
	if lines.len > 0 {
		c.messages.reply(m.Message, content: lines.join('\n')#[..2000], allowed_mentions: nobody)!
	}
}

fn main() {
	mut bot := veyfert.new_client(
		token:   os.getenv('DISCORD_TOKEN')
		intents: .guilds | .guild_messages
	)
	add_afk(mut bot)
	guild_id := os.getenv('GUILD_ID')
	bot.upload_commands(
		guild_id:   if guild_id != '' { discord.Snowflake.parse(guild_id)! } else { none }
		cache_path: '.veyfert/afk.json'
	)!
	bot.run()!
}

fn add_afk(mut bot veyfert.Client) {
	mut afk := &Afk{}
	bot.commands.add(GoAway{
		afk: afk
	})
	bot.on[discord.MessageCreate](fn [mut afk] (m discord.MessageCreate, mut c veyfert.Client) ! {
		heard(mut afk, m, mut c)!
	})
}
