module main

import os
import veyfert
import veyfert.discord
import veyfert.formatter

// An embed builder: /embed opens a form and shows how the embed looks, only to you. From there, edit
// it as many times as you want, and send it to a channel. The bot remembers nothing: the draft is the
// embed of the preview, which Discord sends back with every click.
//
// Run it from the folder that contains veyfert:
//   DISCORD_TOKEN=... GUILD_ID=... v -path "@vlib|@vmodules|$PWD" run veyfert/examples/embed-builder
// It needs Send Messages and Embed Links in the channels where embeds go.

@[veyfert.Modal(custom_id: 'embed:form', title: 'Your embed')]
struct EmbedForm {
mut:
	title  ?string @[veyfert.Label: 'Title'; veyfert.MaxLength: 256]
	text   ?string @[veyfert.Label: 'Text'; veyfert.MaxLength: 4000; veyfert.Paragraph; veyfert.Placeholder: 'With **Markdown**, if you want']
	color  discord.Color = discord.Color{discord.colors.blurple} @[veyfert.Label: 'Color']
	image  ?string @[veyfert.Label: 'Image'; veyfert.MaxLength: 1000; veyfert.Placeholder: 'https://...']
	footer ?string @[veyfert.Label: 'Footer'; veyfert.MaxLength: 1000]
}

// form_of fills the form in with an embed, to edit it.
fn form_of(embed discord.Embed) EmbedForm {
	return EmbedForm{
		title:  embed.title
		text:   embed.description
		color:  discord.Color{embed.color or { 0 }}
		image:  if image := embed.image { ?string(image.url) } else { none }
		footer: if footer := embed.footer { ?string(footer.text) } else { none }
	}
}

fn (f EmbedForm) embed() !discord.Embed {
	if f.title == none && f.text == none {
		return error('An embed needs a title or a text.')
	}
	if image := f.image {
		if !image.starts_with('https://') && !image.starts_with('http://') {
			return error('The image must be a link that starts with https://.')
		}
	}
	return discord.Embed{
		title:       f.title
		description: f.text
		color:       f.color.value
		image:       if image := f.image {
			discord.Media{
				url: image
			}
		} else {
			none
		}
		footer:      if footer := f.footer {
			discord.EmbedFooter{
				text: footer
			}
		} else {
			none
		}
	}
}

// submit shows the preview: a new message after /embed, the same one after Edit.
fn (f EmbedForm) submit(mut ctx veyfert.ModalContext) ! {
	embed := f.embed() or {
		ctx.write(content: err.msg(), ephemeral: true)!
		return
	}
	preview := veyfert.MessageOptions{
		content:    'Only you see this. Choose a channel to send it.'
		embeds:     [embed]
		components: [
			discord.action_row(discord.channel_select(
				custom_id:     'embed:send'
				placeholder:   'Send it to...'
				channel_types: [.guild_text, .guild_announcement]
			)),
			discord.action_row(discord.button(
				style:     .primary
				label:     'Edit'
				custom_id: 'embed:edit'
			), discord.button(
				style:     .danger
				label:     'Discard'
				custom_id: 'embed:discard'
			)),
		]
		ephemeral:  true
	}
	if ctx.interaction.message == none {
		ctx.write(preview)!
	} else {
		ctx.update(preview)!
	}
}

@[veyfert.Contexts('guild')]
@[veyfert.Declare(name: 'embed', description: 'Builds an embed and sends it to a channel')]
@[veyfert.Perms('manage_messages')]
struct BuildEmbed {}

fn (b BuildEmbed) run(mut ctx veyfert.CommandContext) ! {
	ctx.modal(EmbedForm{})!
}

// draft is the embed of the preview that a click came from.
fn draft(ctx &veyfert.ComponentContext) ?discord.Embed {
	preview := ctx.interaction.message or { return none }
	return preview.embeds[0] or { return none }
}

@[veyfert.CustomId('embed:edit')]
struct EditDraft {}

fn (e EditDraft) run(mut ctx veyfert.ComponentContext) ! {
	ctx.modal(form_of(draft(ctx) or { return }))!
}

@[veyfert.CustomId('embed:discard')]
struct DiscardDraft {}

fn (d DiscardDraft) run(mut ctx veyfert.ComponentContext) ! {
	ctx.update(content: 'Discarded.', embeds: [], components: [])!
}

@[veyfert.CustomId('embed:send')]
struct SendDraft {}

fn (s SendDraft) run(mut ctx veyfert.ComponentContext) ! {
	// Discord says what the user may do in the channel they picked.
	channel := ctx.resolved().channels[ctx.values[0] or { return }] or { return }
	perms := discord.Permissions.parse(channel.permissions or { '0' })
	if !perms.has(.send_messages) && !perms.has(.administrator) {
		ctx.write(content: 'You cannot write in ${channel.mention()}.', ephemeral: true)!
		return
	}
	// Through the form, so that only what the user wrote is sent, not what Discord added to it.
	embed := form_of(draft(ctx) or { return }).embed()!
	message := ctx.client.messages.write(channel.id, embeds: [embed]) or {
		ctx.write(
			content:   'I could not write in ${channel.mention()}: ${err.msg()}'
			ephemeral: true
		)!
		return
	}
	ctx.update(
		content:    'Sent: ${formatter.message_link(ctx.guild_id(), channel.id, message.id)}'
		embeds:     []
		components: []
	)!
}

fn main() {
	mut bot := veyfert.new_client(token: os.getenv('DISCORD_TOKEN'))
	add_builder(mut bot)
	guild_id := os.getenv('GUILD_ID')
	bot.upload_commands(
		guild_id:   if guild_id != '' { discord.Snowflake.parse(guild_id)! } else { none }
		cache_path: '.veyfert/embed-builder.json'
	)!
	bot.run()!
}

fn add_builder(mut bot veyfert.Client) {
	bot.commands.add(BuildEmbed{})
	bot.modals.add(EmbedForm{})
	bot.components.add(EditDraft{})
	bot.components.add(DiscardDraft{})
	bot.components.add(SendDraft{})
}
