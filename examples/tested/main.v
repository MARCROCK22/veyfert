module main

import os
import sync
import veyfert
import veyfert.discord

// A bot with tests: members give each other cookies with /cookie, with a button, or by reacting 🍪 to
// a message. main_test.v checks all of it in a second, without Discord and without a token.
//
// Run it from the folder that contains veyfert:
//   DISCORD_TOKEN=... GUILD_ID=... v -path "@vlib|@vmodules|$PWD" run veyfert/examples/tested
// And its tests:
//   v -path "@vlib|@vmodules|$PWD" test veyfert/examples/tested
//
// What makes a bot easy to test: `add_cookies` adds all that the bot does to any client. `main` gives it
// the real one, and the tests one that talks to a fake Discord.

// Jar counts the cookies of each user. Commands and listeners run on several threads, so a mutex guards
// it.
@[heap]
struct Jar {
mut:
	mu      &sync.Mutex = sync.new_mutex()
	cookies map[string]int
}

fn (mut j Jar) give(user_id discord.Snowflake) int {
	j.mu.lock()
	defer {
		j.mu.unlock()
	}
	j.cookies[user_id.str()]++
	return j.cookies[user_id.str()]
}

fn cookies(n int) string {
	return if n == 1 { '1 cookie' } else { '${n} cookies' }
}

@[veyfert.Contexts('guild')]
@[veyfert.Declare(name: 'cookie', description: 'Gives someone a cookie')]
struct GiveCookie {
	jar &Jar
mut:
	user discord.User @[veyfert.Desc: 'Who gets it']
}

fn (g GiveCookie) run(mut ctx veyfert.CommandContext) ! {
	author := ctx.author()
	if g.user.id == author.id {
		ctx.write(content: 'Cookies are for other people.', ephemeral: true)!
		return
	}
	mut jar := g.jar
	total := jar.give(g.user.id)
	ctx.write(
		content:    '🍪 ${author.mention()} gave a cookie to ${g.user.mention()}, who has ${cookies(total)}.'
		components: [
			discord.action_row(discord.button(
				style:     .secondary
				label:     'Give one back'
				custom_id: 'cookie:back:${author.id}:${g.user.id}'
			)),
		]
	)!
}

// GiveBack is the button; its ID says who gave the cookie and who may give one back.
@[veyfert.CustomIdPrefix('cookie:back:')]
struct GiveBack {
	jar &Jar
}

fn (g GiveBack) run(mut ctx veyfert.ComponentContext) ! {
	ids := ctx.custom_id.all_after('cookie:back:').split(':')
	if ctx.author().id.str() != ids[1] {
		ctx.write(content: 'This cookie was not for you.', ephemeral: true)!
		return
	}
	giver := discord.Snowflake.parse(ids[0])!
	mut jar := g.jar
	total := jar.give(giver)
	ctx.update(
		content:    '🍪 ${ctx.author().mention()} gave a cookie back to <@${giver}>, who has ${cookies(total)}.'
		components: []
	)!
}

fn main() {
	mut bot := veyfert.new_client(
		token:   os.getenv('DISCORD_TOKEN')
		intents: .guilds | .guild_message_reactions
	)
	add_cookies(mut bot)
	guild_id := os.getenv('GUILD_ID')
	bot.upload_commands(
		guild_id:   if guild_id != '' { discord.Snowflake.parse(guild_id)! } else { none }
		cache_path: '.veyfert/tested.json'
	)!
	bot.run()!
}

// add_cookies gives a client everything the bot does.
fn add_cookies(mut bot veyfert.Client) {
	mut jar := &Jar{}
	bot.commands.add(GiveCookie{
		jar: jar
	})
	bot.components.add(GiveBack{
		jar: jar
	})
	bot.on[discord.MessageReactionAdd](fn [mut jar] (e discord.MessageReactionAdd, mut c veyfert.Client) ! {
		author_id := e.message_author_id or { return }
		if e.emoji.name != '🍪' || author_id == e.user_id {
			return
		}
		total := jar.give(author_id)
		c.messages.write(e.channel_id,
			content: '🍪 <@${e.user_id}> gave a cookie to <@${author_id}>, who has ${cookies(total)}.'
		)!
	})
}
