module main

import os
import time
import veyfert
import veyfert.discord
import veyfert.plugins

// Channels that show numbers of the server in their name, such as "Members: 1,234". Voice channels
// that nobody can join work best, as they stay in sight at the top of the list.
//
// Run it from the folder that contains veyfert, with the channels and what each one shows:
//   DISCORD_TOKEN=... STATS_CHANNELS='123=Members: {members}|456=Online: {online}' \
//     v -path "@vlib|@vmodules|$PWD" run veyfert/examples/stats-channels
// It knows {members}, {online}, {boosts}, {channels} and {roles}. It needs Manage Channels, and Connect
// in voice channels; it needs no privileged intents, as Discord itself counts the members.

struct Display {
	channel_id discord.Snowflake
	template   string
}

// parse_displays reads STATS_CHANNELS: '<channel ID>=<name>', separated by '|'.
fn parse_displays(text string) ![]Display {
	mut displays := []Display{}
	for part in text.split('|') {
		if part.trim_space() == '' {
			continue
		}
		id, template := part.split_once('=') or {
			return error('`${part}` must be like 123=Members: {members}')
		}
		displays << Display{
			channel_id: discord.Snowflake.parse(id.trim_space()) or {
				return error('`${id}` is not the ID of a channel')
			}
			template:   template.trim_space()
		}
	}
	return displays
}

// thousands writes 1234567 as 1,234,567.
fn thousands(n int) string {
	digits := n.str()
	mut out := ''
	for i, digit in digits {
		if i > 0 && (digits.len - i) % 3 == 0 {
			out += ','
		}
		out += digit.ascii_str()
	}
	return out
}

// name fills the template in.
fn (d Display) name(numbers map[string]int) string {
	mut name := d.template
	for key, value in numbers {
		name = name.replace('{${key}}', thousands(value))
	}
	return name
}

// refresh renames the channels whose numbers changed.
fn refresh(displays []Display, mut c veyfert.Client) ! {
	mut guilds := map[string]map[string]int{} // the numbers of each server, asked for once
	for display in displays {
		channel := c.channels.fetch(display.channel_id)!
		guild_id := channel.guild_id or { continue }
		if guild_id.str() !in guilds {
			// The cached guild does not have the counts: `force` asks Discord, which sends them.
			guild := c.guilds.fetch(guild_id, force: true)!
			guilds[guild_id.str()] = {
				'members':  guild.approximate_member_count or { 0 }
				'online':   guild.approximate_presence_count or { 0 }
				'boosts':   guild.premium_subscription_count or { 0 }
				'channels': c.channels.list(guild_id)!.filter(it.kind != .guild_category).len
				'roles':    c.roles.list(guild_id)!.len
			}
		}
		name := display.name(guilds[guild_id.str()] or { continue })
		if name != channel.name or { '' } {
			c.channels.edit(channel.id, name: name, reason: 'Server stats') or {
				c.logger.warn('channel ${channel.id} keeps its old name: ${err}')
			}
		}
	}
}

fn main() {
	displays := parse_displays(os.getenv('STATS_CHANNELS')) or {
		eprintln('Wrong STATS_CHANNELS: ${err}.')
		exit(1)
	}
	if displays.len == 0 {
		eprintln("Set STATS_CHANNELS, such as '123=Members: {members}'.")
		exit(1)
	}
	mut bot := veyfert.new_client(token: os.getenv('DISCORD_TOKEN'))
	bot.on[veyfert.BotReady](fn [displays] (_ veyfert.BotReady, mut c veyfert.Client) ! {
		refresh(displays, mut c)!
	})
	// Discord lets a channel change its name twice every ten minutes, so more often would only wait.
	mut jobs := &plugins.Scheduler{}
	jobs.every(10 * time.minute, fn [displays] (mut c veyfert.Client) ! {
		refresh(displays, mut c)!
	})
	bot.install(mut jobs)!
	bot.run()!
}
