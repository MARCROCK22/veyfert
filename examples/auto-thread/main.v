module main

import os
import veyfert
import veyfert.discord

// A thread for every message: in the channels you choose, such as one for memes or for questions, each
// message gets a thread, so the channel stays tidy. The thread is called like the first line.
//
// Run it from the folder that contains veyfert:
//   DISCORD_TOKEN=... AUTO_THREAD_CHANNELS=123,456 v -path "@vlib|@vmodules|$PWD" run veyfert/examples/auto-thread
// AUTO_THREAD_GREETING is a message to open each thread with, if you want one. The bot needs Create
// Public Threads, and the Message Content intent, enabled in the Developer Portal, for the names.

const channels = os.getenv('AUTO_THREAD_CHANNELS').split(',').map(it.trim_space()).filter(it != '')
const greeting = os.getenv('AUTO_THREAD_GREETING')

// thread_name is the first line of a message, or its author when it has no text, as with an image.
fn thread_name(m discord.Message) string {
	first := m.content.trim_space().all_before('\n').trim(' #*_~`>|')
	if first == '' {
		return "${m.author.display_name()}'s message"
	}
	runes := first.runes()
	return if runes.len > 80 { runes[..79].string() + '…' } else { first }
}

fn open_thread(m discord.MessageCreate, mut c veyfert.Client) ! {
	// Pins, boosts and other notices are messages too, of other kinds.
	if m.channel_id.str() !in channels || m.author.bot || m.kind !in [.default, .reply] {
		return
	}
	thread_ := c.threads.create_from_message(m.channel_id, m.id, thread_name(m.Message),
		auto_archive_duration: .one_day
		reason:                'A thread for every message'
	)!
	if greeting != '' {
		c.messages.write(thread_.id, content: greeting)!
	}
}

fn main() {
	if channels.len == 0 {
		eprintln('Set AUTO_THREAD_CHANNELS to the IDs of the channels, separated by commas.')
		exit(1)
	}
	mut bot := veyfert.new_client(
		token:   os.getenv('DISCORD_TOKEN')
		intents: .guilds | .guild_messages | .message_content
	)
	bot.on[discord.MessageCreate](open_thread)
	bot.run()!
}
