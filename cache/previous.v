module cache

import json2
import veyfert.discord

// EventKeys are the IDs that say which resource an event is about.
struct EventKeys {
	id         ?discord.Snowflake
	guild_id   ?discord.Snowflake
	channel_id ?discord.Snowflake
	user_id    ?discord.Snowflake
	role_id    ?discord.Snowflake
	ids        []discord.Snowflake
	user       ?EventKey
	role       ?EventKey
}

struct EventKey {
	id discord.Snowflake
}

// previous is what the cache has of the resource an event changes or deletes, as the JSON of the
// event's `old`, or '' when it has nothing. The client reads it before `apply`; bots do not
// need to.
pub fn (mut c Cache) previous(name string, raw string) string {
	if name !in ['MESSAGE_UPDATE', 'MESSAGE_DELETE', 'MESSAGE_DELETE_BULK', 'CHANNEL_UPDATE',
		'THREAD_UPDATE', 'THREAD_DELETE', 'GUILD_UPDATE', 'GUILD_DELETE', 'GUILD_MEMBER_UPDATE',
		'GUILD_MEMBER_REMOVE', 'GUILD_ROLE_UPDATE', 'GUILD_ROLE_DELETE', 'GUILD_EMOJIS_UPDATE',
		'GUILD_STICKERS_UPDATE', 'PRESENCE_UPDATE', 'VOICE_STATE_UPDATE', 'STAGE_INSTANCE_UPDATE',
		'USER_UPDATE'] {
		return ''
	}
	e := json2.decode[EventKeys](raw) or { return '' }
	none_ := discord.Snowflake{}
	id := e.id or { none_ }
	guild_id := e.guild_id or { none_ }
	channel_id := e.channel_id or { none_ }
	user_id := (e.user or { EventKey{} }).id
	match name {
		'MESSAGE_UPDATE', 'MESSAGE_DELETE' {
			return json2.encode(c.message(channel_id, id) or { return '' })
		}
		'MESSAGE_DELETE_BULK' {
			mut old := []discord.Message{}
			for message_id in e.ids {
				old << c.message(channel_id, message_id) or { continue }
			}
			return json2.encode(old)
		}
		'CHANNEL_UPDATE', 'THREAD_UPDATE', 'THREAD_DELETE' {
			return json2.encode(c.channel(id) or { return '' })
		}
		'GUILD_UPDATE', 'GUILD_DELETE' {
			return json2.encode(c.guild(id) or { return '' })
		}
		'GUILD_MEMBER_UPDATE', 'GUILD_MEMBER_REMOVE' {
			return json2.encode(c.member(guild_id, user_id) or { return '' })
		}
		'GUILD_ROLE_UPDATE' {
			role := e.role or { return '' }
			return json2.encode(c.role(guild_id, role.id) or { return '' })
		}
		'GUILD_ROLE_DELETE' {
			return json2.encode(c.role(guild_id, e.role_id or { none_ }) or { return '' })
		}
		'GUILD_EMOJIS_UPDATE' {
			// An empty list says the guild had none only when the guild itself is known.
			emojis := c.emojis(guild_id)
			if emojis.len == 0 && (!c.options.emojis || c.guild(guild_id) == none) {
				return ''
			}
			return json2.encode(emojis)
		}
		'GUILD_STICKERS_UPDATE' {
			stickers := c.stickers(guild_id)
			if stickers.len == 0 && (!c.options.stickers || c.guild(guild_id) == none) {
				return ''
			}
			return json2.encode(stickers)
		}
		'PRESENCE_UPDATE' {
			return json2.encode(c.presence(guild_id, user_id) or { return '' })
		}
		'VOICE_STATE_UPDATE' {
			return json2.encode(c.voice_state(guild_id, e.user_id or { none_ }) or { return '' })
		}
		'STAGE_INSTANCE_UPDATE' {
			return json2.encode(c.stage_instance(channel_id) or { return '' })
		}
		else {
			return json2.encode(c.user(id) or { return '' })
		}
	}
}
