module main

import crypto.rand
import os
import veyfert
import veyfert.discord
import veyfert.server

// Dice, coins and choices without a gateway: Discord sends each command to this bot as an HTTPS
// request, so it holds no connection open and can sleep between commands.
//
// Run it from the folder that contains veyfert:
//   DISCORD_TOKEN=... DISCORD_PUBLIC_KEY=... v -path "@vlib|@vmodules|$PWD" run veyfert/examples/http-interactions
// 1. Copy DISCORD_PUBLIC_KEY from the application's page in the Developer Portal.
// 2. Give Discord a way in with a tunnel or a proxy that speaks HTTPS, such as
//    `cloudflared tunnel --url http://127.0.0.1:8080`.
// 3. Set "Interactions Endpoint URL" in the same page to that address plus /interactions. While it
//    is set, a bot of the same application that uses the gateway gets no commands.
// PORT chooses the port (8080 by default).

// pick returns a number from 0 to n - 1. crypto.rand is safe from several threads, unlike the default
// generator.
fn pick(n int) !int {
	return int(rand.int_u64(u64(n))!)
}

struct Dice {
	count int
	sides int
	bonus int
}

// parse_dice reads dice the way players write them: d20, 2d6 or 3d8+2.
fn parse_dice(text string) !Dice {
	wrong := error('Write the dice like d20, 2d6 or 3d8+2.')
	clean := text.to_lower().replace(' ', '')
	count, rest := clean.split_once('d') or { return wrong }
	mut sides := rest
	mut bonus := 0
	for sign in ['+', '-'] {
		if before, after := rest.split_once(sign) {
			if !after.is_int() || after.len > 4 {
				return wrong
			}
			sides = before
			bonus = if sign == '-' { -after.int() } else { after.int() }
		}
	}
	if (count != '' && !count.is_int()) || !sides.is_int() || count.len > 3 || sides.len > 4 {
		return wrong
	}
	dice := Dice{
		count: if count == '' { 1 } else { count.int() }
		sides: sides.int()
		bonus: bonus
	}
	if dice.count < 1 || dice.count > 50 || dice.sides < 2 || dice.sides > 1000 {
		return error('Between 1 and 50 dice, of 2 to 1000 sides.')
	}
	return dice
}

fn (d Dice) str() string {
	bonus := if d.bonus > 0 {
		'+${d.bonus}'
	} else if d.bonus < 0 {
		d.bonus.str()
	} else {
		''
	}
	return '${d.count}d${d.sides}${bonus}'
}

// roll is the message with the result, and a button to roll the same dice again.
fn (d Dice) roll() !veyfert.MessageOptions {
	mut total := d.bonus
	mut rolls := []string{}
	for _ in 0 .. d.count {
		value := pick(d.sides)! + 1
		total += value
		rolls << value.str()
	}
	detail := if d.count > 1 || d.bonus != 0 {
		'\n-# ${rolls.join(' + ')}${if d.bonus != 0 { ' (${d.bonus})' } else { '' }}'
	} else {
		''
	}
	return veyfert.MessageOptions{
		content:    '🎲 ${d}: **${total}**${detail}'
		components: [
			discord.action_row(discord.button(
				style:     .secondary
				label:     'Roll again'
				custom_id: 'roll:${d}'
			)),
		]
	}
}

@[veyfert.Declare(name: 'roll', description: 'Rolls dice')]
struct RollDice {
mut:
	dice ?string @[veyfert.Desc: 'Such as d20, 2d6 or 3d8+2; d6 by default'; veyfert.MaxLength: 20]
}

fn (r RollDice) run(mut ctx veyfert.CommandContext) ! {
	dice := parse_dice(r.dice or { 'd6' }) or {
		ctx.write(content: err.msg(), ephemeral: true)!
		return
	}
	ctx.write(dice.roll()!)!
}

// RollAgain answers the button; the dice travel in its ID.
@[veyfert.CustomIdPrefix('roll:')]
struct RollAgain {}

fn (r RollAgain) run(mut ctx veyfert.ComponentContext) ! {
	ctx.write(parse_dice(ctx.custom_id.all_after('roll:'))!.roll()!)!
}

@[veyfert.Declare(name: 'flip', description: 'Flips a coin')]
struct FlipCoin {}

fn (f FlipCoin) run(mut ctx veyfert.CommandContext) ! {
	ctx.write(content: if pick(2)! == 0 { '🪙 Heads!' } else { '🪙 Tails!' })!
}

@[veyfert.Declare(name: 'choose', description: 'Chooses for you')]
struct Choose {
mut:
	options string @[veyfert.Desc: 'Separated by commas: pizza, sushi, tacos'; veyfert.MaxLength: 500]
}

fn (c Choose) run(mut ctx veyfert.CommandContext) ! {
	options := c.options.split(',').map(it.trim_space()).filter(it != '')
	if options.len < 2 {
		ctx.write(content: 'Give me at least two, separated by commas.', ephemeral: true)!
		return
	}
	ctx.write(
		content:          '🤔 I choose **${options[pick(options.len)!]}**.'
		allowed_mentions: discord.AllowedMentions{
			parse: []
		}
	)!
}

fn main() {
	mut bot := veyfert.new_client(token: os.getenv('DISCORD_TOKEN'))
	add_commands(mut bot)
	guild_id := os.getenv('GUILD_ID')
	bot.upload_commands(
		guild_id:   if guild_id != '' { discord.Snowflake.parse(guild_id)! } else { none }
		cache_path: '.veyfert/http-interactions.json'
	)!
	port := (os.getenv_opt('PORT') or { '8080' }).int()
	println('Waiting for Discord at http://127.0.0.1:${port}/interactions')
	server.serve(mut bot,
		public_key: os.getenv('DISCORD_PUBLIC_KEY')
		host:       '127.0.0.1' // only the tunnel or the proxy reaches it
		port:       port
	)!
}

fn add_commands(mut bot veyfert.Client) {
	bot.commands.add(RollDice{})
	bot.commands.add(FlipCoin{})
	bot.commands.add(Choose{})
	bot.components.add(RollAgain{})
}
