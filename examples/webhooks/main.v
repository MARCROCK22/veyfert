module main

import os
import veyfert
import veyfert.discord
import veyfert.formatter

// Talking as a character: /say posts a message with any name and picture, through a webhook, which the
// bot creates once in each channel. "Edit as character", in the menu of a message of theirs, changes it.
// For role-play, stories or announcements.
//
// Run it from the folder that contains veyfert:
//   DISCORD_TOKEN=... GUILD_ID=... v -path "@vlib|@vmodules|$PWD" run veyfert/examples/webhooks
// The bot needs Manage Webhooks. Only members who may manage webhooks can use it, as Discord shows
// their messages with an APP tag but not who wrote them; the bot answers whoever did, and logs it.

const webhook_name = 'Characters'

// webhook finds the bot's webhook in a channel, or creates it. Only the bot that made a webhook gets
// its token, so another bot's is of no use.
fn webhook(mut c veyfert.Client, channel_id discord.Snowflake) !(discord.Snowflake, string) {
	for hook in c.webhooks.list(channel_id)! {
		if hook.application_id or { continue } == c.application_id()! {
			if token := hook.token {
				return hook.id, token
			}
		}
	}
	hook := c.webhooks.create(channel_id, webhook_name, 'To talk as characters')!
	return hook.id, hook.token or { return error('Discord gave no token') }
}

@[veyfert.Contexts('guild')]
@[veyfert.Declare(name: 'say', description: 'Says something as a character')]
@[veyfert.Perms('manage_webhooks')]
struct SayAs {
mut:
	name    string              @[veyfert.Desc: 'Who says it'; veyfert.MaxLength: 80]
	text    string              @[veyfert.Desc: 'What they say'; veyfert.MaxLength: 2000]
	picture ?discord.Attachment @[veyfert.Desc: 'Their picture']
}

fn (s SayAs) run(mut ctx veyfert.CommandContext) ! {
	channel_id := ctx.channel_id() or { return }
	lower := s.name.to_lower()
	if lower.contains('discord') || lower.contains('clyde') {
		ctx.write(content: 'Discord does not allow that name.', ephemeral: true)!
		return
	}
	ctx.defer_reply(true)! // finding or creating the webhook takes a while
	id, token := webhook(mut ctx.client, channel_id)!
	message := ctx.client.webhooks.execute(id, token, veyfert.WebhookMessage{
		content:          s.text
		username:         s.name
		avatar_url:       if picture := s.picture { ?string(picture.url) } else { none }
		allowed_mentions: discord.AllowedMentions{
			parse: []
		}
	})!
	ctx.client.logger.info('${ctx.author().username} said ${message.id} as ${s.name}')
	ctx.edit_response(
		content: 'Said: ${formatter.message_link(ctx.guild_id(), channel_id, message.id)}'
	)!
}

@[veyfert.Contexts('guild')]
@[veyfert.MessageMenu('Edit as character')]
@[veyfert.Perms('manage_webhooks')]
struct EditLine {}

fn (e EditLine) run(mut ctx veyfert.CommandContext) ! {
	message := ctx.target_message() or { return }
	if message.webhook_id == none || (message.application_id or { discord.Snowflake{} }) != ctx.client.application_id()! {
		ctx.write(content: 'No character of mine said that.', ephemeral: true)!
		return
	}
	ctx.modal(NewLine{
		text: message.content
	},
		custom_id: 'line:${message.id}'
	)!
}

@[veyfert.CustomIdRegex('^line:')]
@[veyfert.Modal(custom_id: 'line', title: 'What they say')]
struct NewLine {
mut:
	text string @[veyfert.Label: 'Text'; veyfert.MaxLength: 2000; veyfert.Paragraph]
}

fn (n NewLine) submit(mut ctx veyfert.ModalContext) ! {
	channel_id := ctx.channel_id() or { return }
	message_id := discord.Snowflake.parse(ctx.custom_id.all_after('line:'))!
	ctx.defer_reply(true)!
	id, token := webhook(mut ctx.client, channel_id)!
	// A webhook edits its own messages; the bot itself cannot.
	ctx.client.webhooks.edit_message(id, token, message_id, veyfert.WebhookMessage{
		content: n.text
	})!
	ctx.edit_response(content: 'Changed.')!
}

fn main() {
	mut bot := veyfert.new_client(token: os.getenv('DISCORD_TOKEN'))
	add_commands(mut bot)
	guild_id := os.getenv('GUILD_ID')
	bot.upload_commands(
		guild_id:   if guild_id != '' { discord.Snowflake.parse(guild_id)! } else { none }
		cache_path: '.veyfert/webhooks.json'
	)!
	bot.run()!
}

fn add_commands(mut bot veyfert.Client) {
	bot.commands.add(SayAs{})
	bot.commands.add(EditLine{})
	bot.modals.add(NewLine{})
}
