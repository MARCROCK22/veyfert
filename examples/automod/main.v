module main

import os
import sync
import time
import veyfert
import veyfert.discord

// An automatic moderator: it deletes messages with banned words, invites to other servers, too many
// mentions, or that come too fast. Three strikes in ten minutes are a timeout. Members who manage
// messages are exempt. Discord has rules of its own for this (`c.guilds.moderation`); a bot can count
// strikes and follow any rule you write.
//
// Run it from the folder that contains veyfert:
//   DISCORD_TOKEN=... BANNED_WORDS=foo,bar v -path "@vlib|@vmodules|$PWD" run veyfert/examples/automod
// It needs the Message Content intent, enabled in the Developer Portal, and the Manage Messages and
// Moderate Members permissions. LOG_CHANNEL_ID chooses where to log what it does.

const banned_words = os.getenv('BANNED_WORDS').to_lower().split(',').map(it.trim_space()).filter(it != '')
const log_channel_id = discord.Snowflake.parse(os.getenv('LOG_CHANNEL_ID')) or {
	discord.Snowflake{}
}
const max_mentions = 5
const max_strikes = 3
const timeout_minutes = 10

// Window counts what each member did in the last `per`.
struct Window {
	per time.Duration
mut:
	times map[string][]time.Time // by '<guild ID>:<user ID>'
}

fn (mut w Window) add(key string) int {
	now := time.now()
	mut recent := (w.times[key] or { []time.Time{} }).filter(now - it < w.per)
	recent << now
	w.times[key] = recent
	return recent.len
}

// Watch is what the bot remembers. Listeners run on several threads, so a mutex guards it.
@[heap]
struct Watch {
mut:
	mu       &sync.Mutex = sync.new_mutex()
	messages Window      = Window{
		per: 5 * time.second
	}
	strikes  Window = Window{
		per: 10 * time.minute
	}
}

// too_fast counts a message, and tells whether it is more than the fifth in five seconds.
fn (mut w Watch) too_fast(key string) bool {
	w.mu.lock()
	defer {
		w.mu.unlock()
	}
	return w.messages.add(key) > 5
}

// strike counts a strike and returns how many there are; the last one starts over.
fn (mut w Watch) strike(key string) int {
	w.mu.lock()
	defer {
		w.mu.unlock()
	}
	strikes := w.strikes.add(key)
	if strikes >= max_strikes {
		w.strikes.times.delete(key)
	}
	return strikes
}

// broken_rule says what is wrong with the text of a message.
fn broken_rule(m discord.Message) ?string {
	text := m.content.to_lower()
	// Whole words, so that a banned word inside a longer one is fine.
	words := text.fields().map(it.trim('.,;:!?()[]"\'*_~`|')).join(' ')
	for banned in banned_words {
		if ' ${words} '.contains(' ${banned} ') {
			return 'that word is not allowed here'
		}
	}
	for link in ['discord.gg/', 'discord.com/invite/', 'discordapp.com/invite/'] {
		if text.contains(link) {
			return 'invites to other servers are not allowed here'
		}
	}
	if m.mentions.len + m.mention_roles.len > max_mentions {
		return 'that is too many mentions'
	}
	return none
}

fn (mut w Watch) check(m discord.Message, edited bool, mut c veyfert.Client) ! {
	guild_id := m.guild_id or { return }
	if m.author.bot {
		return
	}
	key := '${guild_id}:${m.author.id}'
	fast := !edited && w.too_fast(key)
	reason := broken_rule(m) or {
		if !fast {
			return
		}
		'you are writing too fast'
	}
	perms := c.members.permissions(guild_id, m.author.id)!
	if perms.has(.manage_messages) || perms.has(.administrator) {
		return
	}
	c.messages.delete(m.channel_id, m.id, 'Automod: ${reason}')!
	strikes := w.strike(key)
	mut outcome := 'strike ${strikes} of ${max_strikes}'
	// The bot cannot time out members whose highest role is above its own.
	if strikes >= max_strikes && c.members.moderatable(guild_id, m.author.id)! {
		c.members.timeout(guild_id, m.author.id, timeout_minutes * time.minute, 'Automod: ${max_strikes} strikes')!
		outcome = 'timed out for ${timeout_minutes} minutes'
	}
	c.messages.write(m.channel_id, content: '${m.author.mention()}, ${reason} (${outcome}).')!
	if log_channel_id.is_zero() {
		return
	}
	c.messages.write(log_channel_id,
		embeds: [
			discord.Embed{
				author:      discord.EmbedAuthor{
					name:     '${m.author.username} (${m.author.id})'
					icon_url: m.author.avatar_url(size: 64)
				}
				title:       'Message deleted: ${outcome}'
				description: m.content
				color:       discord.colors.red
				fields:      [
					discord.EmbedField{
						name:   'Why'
						value:  reason
						inline: true
					},
					discord.EmbedField{
						name:   'Where'
						value:  '<#${m.channel_id}>'
						inline: true
					},
				]
				timestamp:   time.now().format_rfc3339()
			},
		]
	)!
}

fn main() {
	mut bot := veyfert.new_client(
		token:   os.getenv('DISCORD_TOKEN')
		intents: .guilds | .guild_messages | .message_content
	)
	add_watch(mut bot)
	bot.run()!
}

fn add_watch(mut bot veyfert.Client) {
	mut watch := &Watch{}
	bot.on[discord.MessageCreate](fn [mut watch] (m discord.MessageCreate, mut c veyfert.Client) ! {
		watch.check(m.Message, false, mut c)!
	})
	// Editing a message is not a way around the rules.
	bot.on[discord.MessageUpdate](fn [mut watch] (m discord.MessageUpdate, mut c veyfert.Client) ! {
		watch.check(m.Message, true, mut c)!
	})
}
