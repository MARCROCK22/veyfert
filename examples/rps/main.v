module main

import crypto.rand
import os
import time
import veyfert
import veyfert.discord
import veyfert.formatter

// Rock, paper, scissors: /rps plays against the bot, or against a member. Each one chooses in secret,
// and the bot shows both hands when they have.
//
// Run it from the folder that contains veyfert:
//   DISCORD_TOKEN=... GUILD_ID=... v -path "@vlib|@vmodules|$PWD" run veyfert/examples/rps
// RPS_SECONDS is how long they have to choose (60 by default).

const time_to_choose = (os.getenv_opt('RPS_SECONDS') or { '60' }).i64() * time.second

enum Hand {
	rock
	paper
	scissors
}

fn (h Hand) emoji() string {
	return match h {
		.rock { '🪨' }
		.paper { '📄' }
		.scissors { '✂️' }
	}
}

// beats: each hand beats the one before it, and rock, the first, beats scissors, the last.
fn (h Hand) beats(other Hand) bool {
	return (int(h) - int(other) + 3) % 3 == 1
}

// Game is a game between two players. The clicks of a collection run one at a time.
@[heap]
struct Game {
	players [2]discord.User
mut:
	hands map[string]Hand // by user ID
}

// result says who won, once both have chosen.
fn (g &Game) result() string {
	one, two := g.players[0], g.players[1]
	a := g.hands[one.id.str()] or { return 'Nobody won: ${one.mention()} did not choose.' }
	b := g.hands[two.id.str()] or { return 'Nobody won: ${two.mention()} did not choose.' }
	end := if a == b {
		'It is a tie!'
	} else {
		'${if a.beats(b) { one.mention() } else { two.mention() }} wins! 🎉'
	}
	return '${one.mention()} ${a.emoji()} ${b.emoji()} ${two.mention()}\n${end}'
}

@[veyfert.Contexts('guild')]
@[veyfert.Declare(name: 'rps', description: 'Rock, paper, scissors')]
struct PlayRps {
mut:
	opponent ?discord.User @[veyfert.Desc: 'Against whom; the bot by default']
}

fn (p PlayRps) run(mut ctx veyfert.CommandContext) ! {
	bot_id := ctx.client.bot_id()!
	author := ctx.author()
	opponent := p.opponent or {
		discord.User{
			id:  bot_id
			bot: true
		}
	}
	if opponent.id == author.id || (opponent.bot && opponent.id != bot_id) {
		ctx.write(content: 'Pick another opponent.', ephemeral: true)!
		return
	}
	mut game := &Game{
		players: [author, opponent]!
	}
	if opponent.id == bot_id {
		// It chooses first, so that it cannot cheat. crypto.rand is safe from several threads.
		game.hands[bot_id.str()] = unsafe { Hand(int(rand.int_u64(3)!)) }
	}
	mut buttons := []discord.Component{}
	for hand in [Hand.rock, .paper, .scissors] {
		buttons << discord.button(
			style:     .secondary
			emoji:     discord.parse_emoji(hand.emoji())
			label:     hand.str().capitalize()
			custom_id: 'rps:${hand}'
		)
	}
	ends := formatter.timestamp(time.now().add(time_to_choose), .relative)
	ctx.write(
		content:    '${author.mention()} against ${opponent.mention()}: choose! It ends ${ends}.'
		components: [discord.action_row(...buttons)]
	)!
	ctx.collect_components(fn [mut game] (mut c veyfert.ComponentContext) ! {
		id := c.author().id
		if id != game.players[0].id && id != game.players[1].id {
			c.write(content: 'This game is not yours. Start one with /rps.', ephemeral: true)!
			return
		}
		if id.str() in game.hands {
			c.write(content: 'You have already chosen.', ephemeral: true)!
			return
		}
		hand := Hand.from(c.custom_id.all_after('rps:'))!
		game.hands[id.str()] = hand
		c.write(content: 'You chose ${hand.emoji()}.', ephemeral: true)!
		if game.hands.len == 2 {
			return veyfert.stop() // nobody is left to choose
		}
	},
		anyone:  true // the opponent too: by default, only whoever ran the command
		timeout: time_to_choose
	)
	ctx.edit_response(content: game.result(), components: [])!
}

fn main() {
	mut bot := veyfert.new_client(
		token:               os.getenv('DISCORD_TOKEN')
		// A game keeps its thread until it ends. With more of them, a few games at once do not leave the
		// other commands waiting.
		interaction_workers: 32
	)
	bot.commands.add(PlayRps{})
	guild_id := os.getenv('GUILD_ID')
	bot.upload_commands(
		guild_id:   if guild_id != '' { discord.Snowflake.parse(guild_id)! } else { none }
		cache_path: '.veyfert/rps.json'
	)!
	bot.run()!
}
