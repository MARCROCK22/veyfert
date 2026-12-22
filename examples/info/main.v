module main

import os
import time
import veyfert
import veyfert.discord
import veyfert.formatter

// An information bot: /info shows what there is to know about a user, the server, a role or a
// channel. Right-click a user or a message, then Apps, for the same without typing.
//
// Run it from the folder that contains veyfert:
//   DISCORD_TOKEN=... GUILD_ID=... v -path "@vlib|@vmodules|$PWD" run veyfert/examples/info
// It needs no permissions and no privileged intents.

// row is a field of an embed, next to the others.
fn row(name string, value string) discord.EmbedField {
	return discord.EmbedField{
		name:   name
		value:  value
		inline: true
	}
}

// when shows a date and how long ago it was, each reader in their own time zone.
fn when(t time.Time) string {
	return '${formatter.timestamp(t, .long_date)} (${formatter.timestamp(t, .relative)})'
}

fn yes_no(value bool) string {
	return if value { 'Yes' } else { 'No' }
}

// length writes a slow mode the way Discord does: 30s, 5m or 2h.
fn length(seconds int) string {
	return if seconds % 3600 == 0 {
		'${seconds / 3600}h'
	} else if seconds % 60 == 0 {
		'${seconds / 60}m'
	} else {
		'${seconds}s'
	}
}

// readable turns the name of an enum's value, such as 'guild_text', into 'Guild text'.
fn readable(name string) string {
	return name.replace('_', ' ').capitalize()
}

fn user_embed(mut ctx veyfert.CommandContext, picked discord.User) !discord.Embed {
	// Discord sends the banner and the accent color only when a user is asked for by ID.
	user := ctx.client.users.fetch(picked.id, force: true)!
	mut fields := [row('ID', '`${user.id}`'), row('Bot', yes_no(user.bot)),
		row('Created', when(user.id.created_at()))]
	mut avatar := user.avatar_url(size: 512)
	mut color := user.accent_color or { discord.colors.blurple }
	if guild_id := ctx.guild_id() {
		// No member: the user is not in this server.
		if member := ctx.client.members.fetch(guild_id, user.id) {
			if member.avatar != none { // one for this server only
				avatar = member.avatar_url(guild_id, size: 512)
			}
			if joined := member.joined_at {
				fields << row('Joined', when(time.parse_iso8601(joined)!))
			}
			if since := member.premium_since {
				fields << row('Boosting since', when(time.parse_iso8601(since)!))
			}
			roles := ctx.client.members.sort_roles(guild_id, user.id)!.filter(it.id != guild_id)
			if roles.len > 0 {
				mut shown := roles#[..15].map(it.mention()).join(' ')
				if roles.len > 15 {
					shown += ' and ${roles.len - 15} more'
				}
				fields << discord.EmbedField{
					name:  'Roles (${roles.len})'
					value: shown
				}
			}
			colored := roles.filter(it.color != 0)
			if colored.len > 0 {
				color = colored[0].color
			}
		}
	}
	return discord.Embed{
		author:      discord.EmbedAuthor{
			name: user.tag()
		}
		title:       user.display_name()
		description: user.mention()
		color:       color
		thumbnail:   discord.Media{
			url: avatar
		}
		image:       if banner := user.banner_url(size: 1024) {
			discord.Media{
				url: banner
			}
		} else {
			none
		}
		fields:      fields
	}
}

@[veyfert.Declare(name: 'user', description: 'About someone')]
struct AboutUser {
mut:
	user ?discord.User @[veyfert.Desc: 'Whom; you by default']
}

fn (a AboutUser) run(mut ctx veyfert.CommandContext) ! {
	ctx.write(embeds: [user_embed(mut ctx, a.user or { ctx.author() })!])!
}

@[veyfert.Contexts('guild')]
@[veyfert.Declare(name: 'server', description: 'About this server')]
struct AboutServer {}

fn (a AboutServer) run(mut ctx veyfert.CommandContext) ! {
	guild := ctx.guild()!
	channels := ctx.client.channels.list(guild.id)!
	text := channels.filter(it.kind in [.guild_text, .guild_announcement]).len
	voice := channels.filter(it.kind in [.guild_voice, .guild_stage_voice]).len
	mut fields := [row('ID', '`${guild.id}`'), row('Owner', formatter.user_mention(guild.owner_id)),
		row('Created', when(guild.id.created_at())), row('Members', guild.member_count.str()),
		row('Channels', '${text} text, ${voice} voice'),
		row('Roles', ctx.client.roles.list(guild.id)!.len.str()),
		row('Boosts', '${guild.premium_subscription_count or { 0 }} (${readable(guild.premium_tier.str())})'),
		row('Verification', readable(guild.verification_level.str()))]
	if code := guild.vanity_url_code {
		fields << row('Invite', 'https://discord.gg/${code}')
	}
	ctx.write(
		embeds: [
			discord.Embed{
				title:       guild.name
				description: guild.description or { '' }
				color:       discord.colors.blurple
				thumbnail:   if icon := guild.icon_url(size: 512) {
					discord.Media{
						url: icon
					}
				} else {
					none
				}
				image:       if banner := guild.banner_url(size: 1024) {
					discord.Media{
						url: banner
					}
				} else {
					none
				}
				fields:      fields
			},
		]
	)!
}

@[veyfert.Contexts('guild')]
@[veyfert.Declare(name: 'role', description: 'About a role')]
struct AboutRole {
mut:
	role discord.Role @[veyfert.Desc: 'Which role']
}

fn (a AboutRole) run(mut ctx veyfert.CommandContext) ! {
	guild_id := ctx.guild_id() or { return }
	r := a.role
	// Discord counts them, so this works without the Server Members intent. It leaves out @everyone.
	members := ctx.client.roles.member_counts(guild_id)![r.id.str()] or { 0 }
	perms := discord.Permissions.parse(r.permissions)
	names := if perms.has(.administrator) { 'Administrator: all of them' } else { perms.names() }
	ctx.write(
		embeds: [
			discord.Embed{
				title:       r.name
				description: r.mention()
				color:       r.color
				fields:      [
					row('ID', '`${r.id}`'),
					row('Members', members.str()),
					row('Color', if r.color == 0 { 'None' } else { '#${r.color:06X}' }),
					row('Created', when(r.id.created_at())),
					row('Shown apart', yes_no(r.hoist)),
					row('Anyone can mention it', yes_no(r.mentionable)),
					discord.EmbedField{
						name:  'Permissions'
						value: if names == '' { 'None' } else { names.replace('_', ' ')#[..1024] }
					},
				]
			},
		]
	)!
}

@[veyfert.Contexts('guild')]
@[veyfert.Declare(name: 'channel', description: 'About a channel')]
struct AboutChannel {
mut:
	channel ?discord.Channel @[veyfert.Desc: 'Which channel; this one by default']
}

fn (a AboutChannel) run(mut ctx veyfert.CommandContext) ! {
	// The channel of an option comes with a few fields; the cache and Discord have all of them.
	c := if picked := a.channel { ctx.client.channels.fetch(picked.id)! } else { ctx.channel()! }
	mut fields := [row('ID', '`${c.id}`'), row('Kind', readable(c.kind.str())),
		row('Created', when(c.id.created_at())), row('Age-restricted', yes_no(c.nsfw))]
	if parent := c.parent_id {
		fields << row('Inside', formatter.channel_mention(parent))
	}
	if seconds := c.rate_limit_per_user {
		if seconds > 0 {
			fields << row('Slow mode', length(seconds))
		}
	}
	if bitrate := c.bitrate {
		fields << row('Bitrate', '${bitrate / 1000} kbps')
	}
	ctx.write(
		embeds: [
			discord.Embed{
				title:       '#${c.name or { 'unnamed' }}'
				description: c.topic or { '' }
				url:         c.url()
				color:       discord.colors.blurple
				fields:      fields
			},
		]
	)!
}

@[veyfert.Declare(name: 'info', description: 'About users, the server, roles and channels')]
struct InfoCommand {
mut:
	user    AboutUser    @[veyfert.Sub]
	server  AboutServer  @[veyfert.Sub]
	role    AboutRole    @[veyfert.Sub]
	channel AboutChannel @[veyfert.Sub]
}

@[veyfert.UserMenu('User info')]
struct UserInfo {}

fn (u UserInfo) run(mut ctx veyfert.CommandContext) ! {
	user := ctx.target_user() or { return }
	ctx.write(embeds: [user_embed(mut ctx, user)!], ephemeral: true)!
}

@[veyfert.UserMenu('Avatar')]
struct Avatar {}

fn (a Avatar) run(mut ctx veyfert.CommandContext) ! {
	user := ctx.target_user() or { return }
	ctx.write(
		embeds:     [
			discord.Embed{
				title: 'Avatar of ${user.display_name()}'
				color: discord.colors.blurple
				image: discord.Media{
					url: user.avatar_url(size: 1024)
				}
			},
		]
		components: [
			discord.action_row(discord.button(
				style: .link
				label: 'Open'
				url:   user.avatar_url(size: 4096)
			)),
		]
		ephemeral:  true
	)!
}

@[veyfert.MessageMenu('Message info')]
struct MessageInfo {}

fn (m MessageInfo) run(mut ctx veyfert.CommandContext) ! {
	message := ctx.target_message() or { return }
	mut fields := [row('ID', '`${message.id}`'), row('Author', message.author.mention()),
		row('Sent', when(message.id.created_at())),
		row('Length', '${message.content.runes().len} characters')]
	if edited := message.edited_timestamp {
		fields << row('Edited', when(time.parse_iso8601(edited)!))
	}
	if message.attachments.len > 0 {
		fields << row('Files', message.attachments#[..10].map('[${it.filename}](${it.url}) (${it.size / 1024} KB)').join('\n')#[..1024])
	}
	if message.reactions.len > 0 {
		mut total := 0
		for reaction in message.reactions {
			total += reaction.count
		}
		fields << row('Reactions', total.str())
	}
	ctx.write(
		embeds:    [
			discord.Embed{
				title:  'Message'
				url:    formatter.message_link(ctx.guild_id(), message.channel_id, message.id)
				color:  discord.colors.blurple
				fields: fields
			},
		]
		ephemeral: true
	)!
}

fn main() {
	mut bot := veyfert.new_client(token: os.getenv('DISCORD_TOKEN'))
	add_commands(mut bot)
	guild_id := os.getenv('GUILD_ID')
	bot.upload_commands(
		guild_id:   if guild_id != '' { discord.Snowflake.parse(guild_id)! } else { none }
		cache_path: '.veyfert/info.json'
	)!
	bot.run()!
}

fn add_commands(mut bot veyfert.Client) {
	bot.commands.add(InfoCommand{})
	bot.commands.add(UserInfo{})
	bot.commands.add(Avatar{})
	bot.commands.add(MessageInfo{})
	// Discord may not have what was asked for, such as a user of a deleted account.
	bot.commands.defaults.on_run_error = fn (mut ctx veyfert.CommandContext, failure IError) ! {
		ctx.client.logger.error('/${ctx.path}: ${failure}')
		ctx.reply_error(content: 'I could not find that out.')!
	}
}
