module main

import os
import veyfert
import veyfert.discord

// A plugin of your own: maintenance.v is a reusable plugin with a command, a guard for the whole bot, a
// hook and a value that it shares. This file is a bot that installs it and reads that value.
//
// Run it from the folder that contains veyfert:
//   DISCORD_TOKEN=... GUILD_ID=... v -path "@vlib|@vmodules|$PWD" run veyfert/examples/plugin

@[veyfert.Declare(name: 'ping', description: 'Answers, unless the bot is in maintenance')]
struct Ping {}

fn (p Ping) run(mut ctx veyfert.CommandContext) ! {
	// The plugin's value, or none in a bot that does not install it.
	mut mode := mode_key.get(ctx.client) or {
		ctx.write(content: 'Pong!')!
		return
	}
	if reason := mode.reason() {
		ctx.write(content: 'Pong! Only you can use me now: ${reason}')! // the owner
	} else {
		ctx.write(content: 'Pong!')!
	}
}

fn main() {
	mut bot := veyfert.new_client(token: os.getenv('DISCORD_TOKEN'))
	bot.commands.add(Ping{})
	mut maintenance := &Maintenance{}
	bot.install(mut maintenance)! // before uploading the commands: it adds one
	guild_id := os.getenv('GUILD_ID')
	bot.upload_commands(
		guild_id:   if guild_id != '' { discord.Snowflake.parse(guild_id)! } else { none }
		cache_path: '.veyfert/plugin.json'
	)!
	bot.run()!
}
