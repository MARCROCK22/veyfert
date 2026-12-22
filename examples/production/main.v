module main

import os
import sync.stdatomic
import time
import veyfert
import veyfert.cache
import veyfert.discord
import veyfert.rest

// A bot ready for a server: settings from the environment, only the shards it is told to run, a cache
// with only what it uses, compression, metrics for Prometheus, and a clean stop that lets the next run
// resume where this one left. settings.v and metrics.v have the first and the last.
//
// Run it from the folder that contains veyfert:
//   DISCORD_TOKEN=... v -path "@vlib|@vmodules|$PWD" run veyfert/examples/production
// or build it once with `v -prod -o bot`, and let systemd or Docker run it and restart it.
//
// Optional settings:
//   SHARDS        the shards of this process, such as 0-3/8; by default, all that Discord recommends
//   METRICS_PORT  http://127.0.0.1:<port>/metrics (9464 by default; 0 turns it off)
//   DATA_DIR      where the sessions are kept (.veyfert by default)
//   DEBUG=1       logs more
//   GUILD_ID      uploads the commands to one server, to try them at once

@[veyfert.Declare(name: 'ping', description: 'How long the bot takes to hear from Discord')]
struct Ping {
	limit veyfert.Cooldown = veyfert.cooldown(3, 10 * time.second)
}

fn (p Ping) run(mut ctx veyfert.CommandContext) ! {
	ctx.write(content: 'Pong! ${ctx.client.latency().milliseconds()} ms')!
}

// stopping is set by the signals that ask the bot to stop. A signal handler may do very little, so it
// only sets this, and a thread does the rest.
const stopping = stdatomic.new_atomic(false)

fn stop_on_signals(mut bot veyfert.Client) ! {
	for signal in [os.Signal.int, os.Signal.term] { // Ctrl+C; systemd and Docker
		os.signal_opt(signal, fn (_ os.Signal) {
			mut flag := stopping
			flag.store(true)
		})!
	}
	spawn fn [mut bot] () {
		mut flag := stopping
		for !flag.load() {
			time.sleep(200 * time.millisecond)
		}
		bot.logger.info('stopping')
		bot.stop() // `run` returns once the events already received are handled
	}()
}

fn main() {
	settings := load_settings(os.environ()) or {
		eprintln('Wrong settings: ${err}.')
		exit(1)
	}
	mut bot := veyfert.new_client(
		token:    settings.token
		shards:   settings.shards
		compress: true
		// What the last run left: Discord sends only what happened since.
		sessions: veyfert.load_sessions(settings.sessions_path())
		cache:    cache.Options{
			// This bot reads none of these. In a big bot, members and users are most of the memory.
			users:           false
			members:         false
			emojis:          false
			stickers:        false
			presences:       false
			voice_states:    false
			stage_instances: false
			bans:            false
		}
	)
	if settings.debug {
		bot.logger.set_level(.debug)
	}
	bot.commands.add(Ping{})
	// Users see that something failed; the log says what.
	bot.commands.defaults.on_run_error = fn (mut ctx veyfert.CommandContext, failure IError) ! {
		ctx.client.logger.error('/${ctx.path}: ${failure}')
		ctx.reply_error(content: 'Something went wrong. It has been written down.')!
	}
	mut metrics := &Metrics{}
	bot.commands.observe(fn [mut metrics] (e veyfert.CommandEvent) {
		metrics.command_ran(e)
	})
	bot.rest.observe(fn [mut metrics] (e rest.RestEvent) {
		metrics.request_made(e)
	})
	if settings.metrics_port > 0 {
		spawn fn [mut metrics, mut bot, settings] () {
			metrics.serve(settings.metrics_port, mut bot) or {
				bot.logger.error('no metrics: ${err}')
			}
		}()
	}
	// The commands are the same in every process, so only the first one uploads them.
	first := if shards := settings.shards { shards.start == 0 } else { true }
	if first {
		guild_id := os.getenv('GUILD_ID')
		bot.upload_commands(
			guild_id:   if guild_id != '' { discord.Snowflake.parse(guild_id)! } else { none }
			cache_path: os.join_path(settings.data_dir, 'production.json')
		)!
	}
	stop_on_signals(mut bot)!
	bot.run()!
	bot.save_sessions(settings.sessions_path())!
	bot.logger.info('stopped; the next run resumes from here')
}
