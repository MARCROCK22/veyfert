module main

import os
import time
import veyfert
import veyfert.cache
import veyfert.discord
import veyfert.formatter

// A log bot: it writes in a channel what happens in the server. Messages edited and deleted, with
// what they said; members who join, leave, or change their roles or nickname; and who banned,
// unbanned or kicked whom, and why.
//
// Run it from the folder that contains veyfert:
//   DISCORD_TOKEN=... LOG_CHANNEL_ID=... v -path "@vlib|@vmodules|$PWD" run veyfert/examples/logs
// It needs the Server Members and Message Content intents, enabled in the Developer Portal under
// Bot, and the View Audit Log permission to know who banned or kicked.
// Discord does not say what a deleted message said. The bot knows it from its cache: the last 500
// messages of each channel, sent since it started.

const log_channel_id = discord.Snowflake.parse(os.getenv('LOG_CHANNEL_ID')) or {
	discord.Snowflake{}
}

// Kind is what an entry is about; it chooses the color.
enum Kind {
	added
	changed
	removed
}

// record writes an entry in the log channel. Mentions inside an embed ping nobody.
fn record(mut c veyfert.Client, kind Kind, user discord.User, text string, fields []discord.EmbedField) ! {
	c.messages.write(log_channel_id,
		embeds: [
			discord.Embed{
				author:      discord.EmbedAuthor{
					name:     '${user.username} (${user.id})'
					icon_url: user.avatar_url(size: 64)
				}
				description: text
				color:       match kind {
					.added { discord.colors.green }
					.changed { discord.colors.gold }
					.removed { discord.colors.red }
				}
				fields:      fields
				timestamp:   time.now().format_rfc3339()
			},
		]
	)!
}

fn field(name string, value string) discord.EmbedField {
	return discord.EmbedField{
		name:  name
		value: value
	}
}

// said is what a message said, within the 1024 characters of a field.
fn said(m discord.Message) string {
	mut parts := []string{}
	if m.content != '' {
		text := m.content.runes()
		parts << if text.len > 900 { text[..900].string() + '…' } else { m.content }
	}
	if m.attachments.len > 0 {
		parts << '📎 ${m.attachments.len} files'
	}
	return if parts.len > 0 { parts.join('\n') } else { '*No text*' }
}

// message_edited also hears of the previews that Discord adds to links, which change no text.
fn message_edited(e discord.MessageUpdate, mut c veyfert.Client) ! {
	old := e.old or { return } // sent before the bot started
	if old.author.bot || old.content == e.content {
		return
	}
	record(mut c, .changed, old.author, 'Edited ${formatter.hyperlink('a message', e.url())} in ${formatter.channel_mention(e.channel_id)}',
		[
			field('Before', said(old)),
			field('After', said(e.Message)),
		])!
}

fn message_deleted(e discord.MessageDelete, mut c veyfert.Client) ! {
	old := e.old or { return }
	if old.author.bot {
		return
	}
	record(mut c, .removed, old.author, 'A message was deleted in ${formatter.channel_mention(e.channel_id)}',
		[
			field('It said', said(old)),
		])!
}

// messages_purged logs a bulk deletion as one entry with a file, however many messages went.
fn messages_purged(e discord.MessageDeleteBulk, mut c veyfert.Client) ! {
	mut lines := []string{}
	for m in e.old {
		lines << '[${m.timestamp}] ${m.author.username} (${m.author.id}): ${said(m)}'
	}
	c.messages.write(log_channel_id,
		content: '🧹 ${e.ids.len} messages were deleted in ${formatter.channel_mention(e.channel_id)}; I had ${e.old.len} of them.'
		files:   if lines.len > 0 {
			[
				discord.File{
					name: 'deleted.txt'
					data: lines.join('\n').bytes()
				},
			]
		} else {
			[]
		}
	)!
}

fn member_joined(e discord.GuildMemberAdd, mut c veyfert.Client) ! {
	user := e.user or { return }
	record(mut c, .added, user, '${user.mention()} joined. Their account is from ${formatter.timestamp(user.id.created_at(), .relative)}.',
		[])!
}

fn member_left(e discord.GuildMemberRemove, mut c veyfert.Client) ! {
	old := e.old or { discord.Member{} }
	roles := old.roles.map(formatter.role_mention(it)).join(' ')
	record(mut c, .removed, e.user, '${e.user.mention()} left.', if roles != '' {
		[field('They had', roles)]
	} else {
		[]
	})!
}

// member_changed compares a member with what the cache had: their roles and their nickname.
fn member_changed(e discord.GuildMemberUpdate, mut c veyfert.Client) ! {
	old := e.old or { return }
	user := e.user or { return }
	mut fields := []discord.EmbedField{}
	given := e.roles.filter(it !in old.roles)
	taken := old.roles.filter(it !in e.roles)
	if given.len > 0 {
		fields << field('Roles given', given.map(formatter.role_mention(it)).join(' '))
	}
	if taken.len > 0 {
		fields << field('Roles taken', taken.map(formatter.role_mention(it)).join(' '))
	}
	before := old.nick or { 'none' }
	after := e.nick or { 'none' }
	if before != after {
		fields << field('Nickname', '${before} → ${after}')
	}
	if fields.len > 0 {
		record(mut c, .changed, user, '${user.mention()} changed.', fields)!
	}
}

// moderated reads the audit log's own event, which says who did it and why.
fn moderated(e discord.GuildAuditLogEntryCreate, mut c veyfert.Client) ! {
	kind, action := match e.action_type {
		.member_ban_add { Kind.removed, 'banned' }
		.member_ban_remove { Kind.added, 'unbanned' }
		.member_kick { Kind.removed, 'kicked' }
		else { return }
	}
	user := c.users.fetch(e.target_id or { return })!
	by := if id := e.user_id { formatter.user_mention(id) } else { 'someone' }
	record(mut c, kind, user, '${user.mention()} was ${action} by ${by}.', [
		field('Reason', e.reason or { 'None given' }),
	])!
}

fn main() {
	if log_channel_id.is_zero() {
		eprintln('Set LOG_CHANNEL_ID to the channel where the log goes.')
		exit(1)
	}
	mut bot := veyfert.new_client(
		token:   os.getenv('DISCORD_TOKEN')
		intents: .guilds | .guild_members | .guild_moderation | .guild_messages | .message_content
		cache:   cache.Options{
			messages: 500
		}
	)
	bot.on[discord.MessageUpdate](message_edited)
	bot.on[discord.MessageDelete](message_deleted)
	bot.on[discord.MessageDeleteBulk](messages_purged)
	bot.on[discord.GuildMemberAdd](member_joined)
	bot.on[discord.GuildMemberRemove](member_left)
	bot.on[discord.GuildMemberUpdate](member_changed)
	bot.on[discord.GuildAuditLogEntryCreate](moderated)
	bot.on[veyfert.BotReady](fn (e veyfert.BotReady, mut c veyfert.Client) ! {
		c.logger.info('Logging to ${log_channel_id} as ${e.user.username}')
	})
	bot.run()!
}
