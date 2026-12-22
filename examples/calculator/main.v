module main

import math
import os
import veyfert
import veyfert.discord

// A calculator: /calc opens one made of buttons, only for you, or answers at once with
// `/calc sum:2*(3+4)`. The bot remembers nothing: what is on the screen is the text of the message, which
// Discord sends back with every button.
//
// Run it from the folder that contains veyfert:
//   DISCORD_TOKEN=... GUILD_ID=... v -path "@vlib|@vmodules|$PWD" run veyfert/examples/calculator

const max_length = 60 // characters of a sum

// Parser reads a sum from left to right. Each method reads what binds tighter than the one before it:
// sums are made of products, and products of values.
struct Parser {
	text string
mut:
	at int
}

// calculate works a sum out, such as '2*(3+4)'.
fn calculate(text string) !f64 {
	mut p := Parser{
		text: text.replace(' ', '')
	}
	if p.text == '' {
		return error('there is nothing to work out')
	}
	if p.text.len > max_length {
		return error('it is too long')
	}
	result := p.sum()!
	if p.at < p.text.len {
		return error('`${p.text[p.at..]}` is out of place')
	}
	if math.is_inf(result, 0) || math.is_nan(result) {
		return error('it is too big')
	}
	return result
}

// take reads the next character if it is one of these.
fn (mut p Parser) take(options string) ?u8 {
	if p.at < p.text.len && options.contains_u8(p.text[p.at]) {
		p.at++
		return p.text[p.at - 1]
	}
	return none
}

fn (mut p Parser) sum() !f64 {
	mut left := p.product()!
	for {
		sign := p.take('+-') or { return left }
		right := p.product()!
		left = if sign == `+` { left + right } else { left - right }
	}
	return left
}

fn (mut p Parser) product() !f64 {
	mut left := p.value()!
	for {
		sign := p.take('*/') or { return left }
		right := p.value()!
		if sign == `/` && right == 0 {
			return error('nothing can be divided by zero')
		}
		left = if sign == `*` { left * right } else { left / right }
	}
	return left
}

fn (mut p Parser) value() !f64 {
	if _ := p.take('-') {
		return -p.value()!
	}
	if _ := p.take('(') {
		inside := p.sum()!
		p.take(')') or { return error('a parenthesis is not closed') }
		return inside
	}
	start := p.at
	for {
		p.take('0123456789.') or { break }
	}
	number := p.text[start..p.at]
	if number == '' || number == '.' || number.count('.') > 1 {
		return error('a number is missing')
	}
	return number.f64()
}

// show writes a result without the noise of the decimals: 0.1+0.2 is 0.3.
fn show(n f64) string {
	if math.abs(n) >= 1e15 {
		return '${n:.6e}'
	}
	text := '${n:.10f}'.trim_right('0').trim_right('.')
	return if text in ['-0', ''] { '0' } else { text }
}

const keys = [['C', '(', ')', '⌫'], ['7', '8', '9', '/'], ['4', '5', '6', '*'], ['1', '2', '3',
	'-'], ['0', '.', '=', '+']]

// Screen is what the calculator shows: the sum, and its result after pressing =.
struct Screen {
	sum    string
	result string
}

fn (s Screen) message() veyfert.MessageOptions {
	mut rows := []discord.Component{}
	for row in keys {
		mut buttons := []discord.Component{}
		for key in row {
			buttons << discord.button(
				style:     match key {
					'C', '⌫' { .danger }
					'=' { .success }
					'(', ')', '/', '*', '-', '+' { .primary }
					else { .secondary }
				}
				label:     key
				custom_id: 'calc:${key}'
			)
		}
		rows << discord.action_row(...buttons)
	}
	sum := if s.sum == '' { '0' } else { s.sum }
	return veyfert.MessageOptions{
		content:    '```\n${sum}\n= ${s.result}\n```'
		components: rows
		ephemeral:  true
	}
}

// read_screen gets the screen back from the text of the message.
fn read_screen(content string) Screen {
	lines := content.split_into_lines()
	sum := lines[1] or { '0' }
	return Screen{
		sum:    if sum == '0' { '' } else { sum }
		result: (lines[2] or { '' }).all_after('=').trim_space()
	}
}

fn (s Screen) press(key string) Screen {
	match key {
		'C' {
			return Screen{}
		}
		'⌫' {
			return Screen{
				sum: s.sum#[..-1]
			}
		}
		'=' {
			result := calculate(s.sum) or { return Screen{s.sum, 'Error: ${err}'} }
			return Screen{s.sum, show(result)}
		}
		else {
			// After a result, an operator goes on from it and anything else starts over.
			mut sum := s.sum
			if s.result != '' && !s.result.starts_with('Error') {
				sum = if key in ['+', '-', '*', '/'] { s.result } else { '' }
			}
			return Screen{
				sum: if sum.len < max_length { sum + key } else { sum }
			}
		}
	}
}

@[veyfert.Declare(name: 'calc', description: 'Opens a calculator, or works a sum out')]
struct Calc {
mut:
	sum ?string @[veyfert.Desc: 'Such as 2*(3+4); without it, a calculator opens'; veyfert.MaxLength: 60]
}

fn (c Calc) run(mut ctx veyfert.CommandContext) ! {
	sum := c.sum or {
		ctx.write(Screen{}.message())!
		return
	}
	result := calculate(sum) or {
		ctx.write(content: 'I cannot work that out: ${err}.', ephemeral: true)!
		return
	}
	ctx.write(content: '`${sum.replace('`', '')}` = **${show(result)}**')!
}

@[veyfert.CustomIdPrefix('calc:')]
struct PressKey {}

fn (p PressKey) run(mut ctx veyfert.ComponentContext) ! {
	message := ctx.interaction.message or { return }
	ctx.update(read_screen(message.content).press(ctx.custom_id.all_after('calc:')).message())!
}

fn main() {
	mut bot := veyfert.new_client(token: os.getenv('DISCORD_TOKEN'))
	bot.commands.add(Calc{})
	bot.components.add(PressKey{})
	guild_id := os.getenv('GUILD_ID')
	bot.upload_commands(
		guild_id:   if guild_id != '' { discord.Snowflake.parse(guild_id)! } else { none }
		cache_path: '.veyfert/calculator.json'
	)!
	bot.run()!
}
