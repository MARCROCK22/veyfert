module main

import json2
import os
import sync
import veyfert
import veyfert.discord

// A counting channel: members count up from 1, one number each, and nobody twice in a row. A wrong
// number starts over. /count shows where the count is and the record.
//
// Run it from the folder that contains veyfert:
//   DISCORD_TOKEN=... COUNTING_CHANNEL_ID=... v -path "@vlib|@vmodules|$PWD" run veyfert/examples/counting
// It needs the Message Content intent, enabled in the Developer Portal, and Send Messages and Add
// Reactions in the channel. COUNTING_FILE chooses the file (counting.json by default).

const counting_channel_id = discord.Snowflake.parse(os.getenv('COUNTING_CHANNEL_ID')) or {
	discord.Snowflake{}
}

// Count is what the file has.
struct Count {
mut:
	number     int
	user_id    discord.Snowflake // who said it
	message_id discord.Snowflake // where
	record     int               // the best of the counts that ended
}

fn (c Count) best() int {
	return if c.number > c.record { c.number } else { c.record }
}

// Game holds the count. The listeners run one at a time, but /count runs on another thread, so a
// mutex guards it.
@[heap]
struct Game {
	path string
mut:
	mu    &sync.Mutex = sync.new_mutex()
	count Count
}

fn load_game(path string) !&Game {
	return &Game{
		path:  path
		count: if os.exists(path) {
			json2.decode[Count](os.read_file(path)!)!
		} else {
			Count{}
		}
	}
}

fn (mut g Game) now() Count {
	g.mu.lock()
	defer {
		g.mu.unlock()
	}
	return g.count
}

// set changes the count and writes it, through a temporary file, so that a crash never leaves half
// of it.
fn (mut g Game) set(count Count) ! {
	g.mu.lock()
	defer {
		g.mu.unlock()
	}
	g.count = count
	os.write_file('${g.path}.tmp', json2.encode(count))!
	os.mv('${g.path}.tmp', g.path)!
}

// said handles a message in the channel. Messages that do not start with a number are just talk.
fn (mut g Game) said(m discord.MessageCreate, mut c veyfert.Client) ! {
	if m.channel_id != counting_channel_id || m.author.bot {
		return
	}
	word := m.content.trim_space().all_before(' ')
	if word == '' || word.len > 9 || !word.bytes().all(it.is_digit()) {
		return
	}
	count := g.now()
	next := count.number + 1
	twice := m.author.id == count.user_id && count.number > 0
	if word.int() == next && !twice {
		g.set(
			number:     next
			user_id:    m.author.id
			message_id: m.id
			record:     count.record
		)!
		beaten := count.record > 0 && next == count.record + 1
		c.reactions.add(m.channel_id, m.id, if beaten { '🏆' } else { '✅' })!
		return
	}
	g.set(record: count.best())!
	c.reactions.add(m.channel_id, m.id, '❌')!
	why := if twice { 'nobody counts twice in a row' } else { 'the next number was ${next}' }
	c.messages.reply(m.Message,
		content: '${m.author.mention()} broke the count at **${count.number}**: ${why}. Start again from **1**.'
	)!
}

// deleted helps when someone deletes the last number, so the next member does not guess wrong.
fn (mut g Game) deleted(m discord.MessageDelete, mut c veyfert.Client) ! {
	count := g.now()
	if count.number > 0 && m.id == count.message_id {
		c.messages.write(m.channel_id,
			content: 'Someone deleted the last number. It was **${count.number}**, so the next one is **${count.number + 1}**.'
		)!
	}
}

@[veyfert.Declare(name: 'count', description: 'Shows where the count is')]
struct ShowCount {
	game &Game
}

fn (s ShowCount) run(mut ctx veyfert.CommandContext) ! {
	mut game := s.game
	count := game.now()
	ctx.write(
		content: 'The next number is **${count.number + 1}**. The record is **${count.best()}**.'
	)!
}

fn main() {
	if counting_channel_id.is_zero() {
		eprintln('Set COUNTING_CHANNEL_ID to the ID of the channel to count in.')
		exit(1)
	}
	path := os.getenv_opt('COUNTING_FILE') or { 'counting.json' }
	mut bot := veyfert.new_client(
		token:   os.getenv('DISCORD_TOKEN')
		intents: .guilds | .guild_messages | .message_content
		workers: 1 // listeners run one at a time, in the order of the messages
	)
	add_game(mut bot, path) or { panic('cannot read ${path}: ${err}') }
	guild_id := os.getenv('GUILD_ID')
	bot.upload_commands(
		guild_id:   if guild_id != '' { discord.Snowflake.parse(guild_id)! } else { none }
		cache_path: '.veyfert/counting.json'
	)!
	bot.run()!
}

fn add_game(mut bot veyfert.Client, path string) !&Game {
	mut game := load_game(path)!
	bot.commands.add(ShowCount{
		game: game
	})
	bot.on[discord.MessageCreate](fn [mut game] (m discord.MessageCreate, mut c veyfert.Client) ! {
		game.said(m, mut c)!
	})
	bot.on[discord.MessageDelete](fn [mut game] (m discord.MessageDelete, mut c veyfert.Client) ! {
		game.deleted(m, mut c)!
	})
	return game
}
