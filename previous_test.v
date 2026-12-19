module veyfert

import time
import veyfert.cache
import veyfert.discord
import veyfert.rest

fn sf(v u64) discord.Snowflake {
	return discord.Snowflake{v}
}

// Answers gives every request the same body.
@[heap]
struct Answers {
mut:
	body string = '{}'
}

fn (mut a Answers) send(_ rest.HttpRequest) !rest.HttpResponse {
	return rest.HttpResponse{
		status: 200
		body:   a.body
	}
}

const loaded_guild = '{"id":"30","name":"Old name","owner_id":"1","channels":[{"id":"40","type":0,"name":"old-channel","permission_overwrites":[{"id":"30","type":0,"allow":"0","deny":"1024"}]}],"threads":[{"id":"41","type":11,"name":"old-thread","parent_id":"40"}],"roles":[{"id":"50","name":"old-role","permissions":"8"}],"members":[{"user":{"id":"7","username":"ana"},"nick":"old-nick","roles":["50"]}],"presences":[{"user":{"id":"7"},"status":"idle"}],"voice_states":[{"channel_id":"45","user_id":"7","session_id":"s"}],"stage_instances":[{"id":"60","guild_id":"30","channel_id":"46","topic":"old-topic","privacy_level":2}],"emojis":[{"id":"70","name":"old_emoji"}]}'

fn message(id int, content string) string {
	return '{"id":"${id}","channel_id":"40","guild_id":"30","author":{"id":"7","username":"ana"},"content":"${content}","timestamp":"t","type":0,"embeds":[{"title":"an embed"}],"components":[{"type":1,"components":[]}]}'
}

// loaded_client knows guild 30 and messages 1 to 3 of its channel 40.
fn loaded_client() (&Client, &Answers) {
	mut c := new_client(
		token:   'test'
		intents: .guilds | .guild_messages | .guild_members
		cache:   cache.Options{
			messages: 10
		}
	)
	c.logger.set_level(.fatal)
	answers := &Answers{}
	c.rest.transport = answers
	c.dispatch(0, 'RAW_GUILD_CREATE', loaded_guild)
	for id in 1 .. 4 {
		c.dispatch(0, 'MESSAGE_CREATE', message(id, 'text ${id}'))
	}
	return c, answers
}

// listens makes `c` send to the channel it returns what `read` takes from each event of type T.
fn listens[T](mut c Client, read fn (T) string) chan string {
	got := chan string{cap: 8}
	c.on[T](fn [got, read] [T](e T, mut _ Client) ! {
		got <- read(e)
	})
	return got
}

fn next_text(got chan string) string {
	select {
		text := <-got {
			return text
		}
		5 * time.second {
		}
	}
	return '(no event)'
}

fn text_of(m ?discord.Message) string {
	old := m or { return '(none)' }
	title := (old.embeds[0] or { discord.Embed{} }).title or { '' }
	return '${old.content}/${old.author.username}/${title}/${(old.components or { discord.RawJson{} }).text != ''}'
}

fn test_message_events_carry_the_cached_message() {
	mut c, _ := loaded_client()
	edits := listens[discord.MessageUpdate](mut c, fn (e discord.MessageUpdate) string {
		return '${e.content} was ${text_of(e.old)}'
	})
	deletes := listens[discord.MessageDelete](mut c, fn (e discord.MessageDelete) string {
		return '${e.id} was ${text_of(e.old)}'
	})
	bulk := listens[discord.MessageDeleteBulk](mut c, fn (e discord.MessageDeleteBulk) string {
		return '${e.ids.len} were ${e.old.map(it.content)}'
	})
	c.start_workers()
	c.dispatch(0, 'MESSAGE_UPDATE', message(1, 'edited'))
	assert next_text(edits) == 'edited was text 1/ana/an embed/true'
	c.dispatch(0, 'MESSAGE_UPDATE', message(1, 'edited again'))
	assert next_text(edits) == 'edited again was edited/ana/an embed/true'
	c.dispatch(0, 'MESSAGE_UPDATE', message(9, 'unknown'))
	assert next_text(edits) == 'unknown was (none)'
	c.dispatch(0, 'MESSAGE_DELETE', '{"id":"1","channel_id":"40","guild_id":"30"}')
	assert next_text(deletes) == '1 was edited again/ana/an embed/true'
	c.dispatch(0, 'MESSAGE_DELETE', '{"id":"1","channel_id":"40","guild_id":"30"}')
	assert next_text(deletes) == '1 was (none)'
	c.dispatch(0, 'MESSAGE_DELETE_BULK', '{"ids":["3","9","2"],"channel_id":"40","guild_id":"30"}')
	assert next_text(bulk) == "3 were ['text 3', 'text 2']"
}

fn test_channel_and_guild_events_carry_what_was_cached() {
	mut c, _ := loaded_client()
	channels := listens[discord.ChannelUpdate](mut c, fn (e discord.ChannelUpdate) string {
		old := e.old or { discord.Channel{} }
		return '${e.name or { '' }} was ${old.name or { '' }} with ${old.permission_overwrites.map(it.deny)}'
	})
	threads := listens[discord.ThreadUpdate](mut c, fn (e discord.ThreadUpdate) string {
		return (e.old or { discord.Channel{} }).name or { '' }
	})
	closed := listens[discord.ThreadDelete](mut c, fn (e discord.ThreadDelete) string {
		return (e.old or { discord.Channel{} }).name or { '' }
	})
	guilds := listens[discord.GuildUpdate](mut c, fn (e discord.GuildUpdate) string {
		return '${e.name} was ${(e.old or { discord.Guild{} }).name}'
	})
	left := listens[discord.GuildDelete](mut c, fn (e discord.GuildDelete) string {
		return (e.old or { discord.Guild{} }).name
	})
	stages := listens[discord.StageInstanceUpdate](mut c, fn (e discord.StageInstanceUpdate) string {
		return (e.old or { discord.StageInstance{} }).topic
	})
	c.start_workers()
	c.dispatch(0, 'CHANNEL_UPDATE', '{"id":"40","type":0,"guild_id":"30","name":"new-channel"}')
	assert next_text(channels) == "new-channel was old-channel with ['1024']"
	c.dispatch(0, 'THREAD_UPDATE', '{"id":"41","type":11,"guild_id":"30","name":"new-thread"}')
	assert next_text(threads) == 'old-thread'
	c.dispatch(0, 'THREAD_DELETE', '{"id":"41","type":11,"guild_id":"30","parent_id":"40"}')
	assert next_text(closed) == 'new-thread'
	c.dispatch(0, 'STAGE_INSTANCE_UPDATE', '{"id":"60","guild_id":"30","channel_id":"46","topic":"new","privacy_level":2}')
	assert next_text(stages) == 'old-topic'
	c.dispatch(0, 'GUILD_UPDATE', '{"id":"30","name":"New name","owner_id":"1"}')
	assert next_text(guilds) == 'New name was Old name'
	c.dispatch(0, 'GUILD_DELETE', '{"id":"30"}')
	assert next_text(left) == 'New name'
}

fn test_member_and_role_events_carry_what_was_cached() {
	mut c, _ := loaded_client()
	members := listens[discord.GuildMemberUpdate](mut c, fn (e discord.GuildMemberUpdate) string {
		old := e.old or { discord.Member{} }
		return '${old.nick or { '' }} with ${old.roles}'
	})
	leaves := listens[discord.GuildMemberRemove](mut c, fn (e discord.GuildMemberRemove) string {
		return '${(e.old or { discord.Member{} }).roles}'
	})
	roles := listens[discord.GuildRoleUpdate](mut c, fn (e discord.GuildRoleUpdate) string {
		return '${e.role.name} was ${(e.old or { discord.Role{} }).name}'
	})
	removed := listens[discord.GuildRoleDelete](mut c, fn (e discord.GuildRoleDelete) string {
		return (e.old or { discord.Role{} }).name
	})
	presences := listens[discord.PresenceUpdate](mut c, fn (e discord.PresenceUpdate) string {
		return '${e.status} was ${(e.old or { discord.MemberPresence{} }).status}'
	})
	voices := listens[discord.VoiceStateUpdate](mut c, fn (e discord.VoiceStateUpdate) string {
		old := e.old or { return 'joined' }
		return 'in ${old.channel_id or { sf(0) }}, left ${e.channel_id == none}'
	})
	users := listens[discord.UserUpdate](mut c, fn (e discord.UserUpdate) string {
		return '${e.username} was ${(e.old or { discord.User{} }).username}'
	})
	emojis := listens[discord.GuildEmojisUpdate](mut c, fn (e discord.GuildEmojisUpdate) string {
		old := e.old or { return '(none)' }
		return '${old.map(it.name or { '' })}'
	})
	stickers := listens[discord.GuildStickersUpdate](mut c, fn (e discord.GuildStickersUpdate) string {
		old := e.old or { return '(none)' }
		return '${old.len} before'
	})
	c.start_workers()
	c.dispatch(0, 'GUILD_MEMBER_UPDATE', '{"guild_id":"30","user":{"id":"7","username":"ana"},"nick":"new","roles":["51"]}')
	assert next_text(members) == 'old-nick with [50]'
	c.dispatch(0, 'GUILD_MEMBER_REMOVE', '{"guild_id":"30","user":{"id":"7","username":"ana"}}')
	assert next_text(leaves) == '[51]'
	c.dispatch(0, 'GUILD_ROLE_UPDATE', '{"guild_id":"30","role":{"id":"50","name":"new-role"}}')
	assert next_text(roles) == 'new-role was old-role'
	c.dispatch(0, 'GUILD_ROLE_DELETE', '{"guild_id":"30","role_id":"50"}')
	assert next_text(removed) == 'new-role'
	c.dispatch(0, 'PRESENCE_UPDATE', '{"guild_id":"30","user":{"id":"7"},"status":"dnd"}')
	assert next_text(presences) == 'dnd was idle'
	c.dispatch(0, 'VOICE_STATE_UPDATE', '{"guild_id":"30","channel_id":null,"user_id":"7","session_id":"s"}')
	assert next_text(voices) == 'in 45, left true'
	c.dispatch(0, 'VOICE_STATE_UPDATE', '{"guild_id":"30","channel_id":"45","user_id":"7","session_id":"s"}')
	assert next_text(voices) == 'joined'
	c.dispatch(0, 'USER_UPDATE', '{"id":"7","username":"anna"}')
	assert next_text(users) == 'anna was ana'
	c.dispatch(0, 'GUILD_EMOJIS_UPDATE', '{"guild_id":"30","emojis":[]}')
	assert next_text(emojis) == "['old_emoji']"
	// The guild came without stickers, so it had none; of another guild nothing is known.
	c.dispatch(0, 'GUILD_STICKERS_UPDATE', '{"guild_id":"30","stickers":[]}')
	assert next_text(stickers) == '0 before'
	c.dispatch(0, 'GUILD_STICKERS_UPDATE', '{"guild_id":"31","stickers":[]}')
	assert next_text(stickers) == '(none)'
}

fn test_waiting_calls_get_the_old_value_and_raw_listeners_do_not() {
	mut c, _ := loaded_client()
	raw := chan string{cap: 8}
	c.on_raw(fn [raw] (e RawEvent, mut _ Client) ! {
		raw <- e.data
	})
	c.start_workers()
	spawn fn [mut c] () {
		for {
			c.mu.lock()
			waiting := c.collectors['MESSAGE_DELETE'].len > 0
			c.mu.unlock()
			if waiting {
				break
			}
			time.sleep(time.millisecond)
		}
		c.dispatch(0, 'MESSAGE_DELETE', '{"id":"2","channel_id":"40"}')
	}()
	e := c.wait_for[discord.MessageDelete](fn (e discord.MessageDelete) bool {
		return (e.old or { discord.Message{} }).content == 'text 2'
	}, 5 * time.second) or { panic('the filter did not see the old message') }
	assert e.id == sf(2)
	assert next_text(raw) == '{"id":"2","channel_id":"40"}'
}

fn test_with_old_keeps_the_json_valid() {
	assert with_old('{"id":"1"}', '') == '{"id":"1"}'
	assert with_old('{"id":"1"} ', '[]') == '{"id":"1","old":[]}'
	assert with_old('{ }', '{}') == '{ "old":{}}'
	assert with_old('', '{}') == ''
}

// connected makes the client run the shard of every guild, as `run` does.
fn connected(mut c Client) {
	c.total_shards = 1
	c.shards = [&Shard{
		total:  1
		client: c
	}]
}

// What the bot changes itself must not reach the cache before its event, or `old` is lost.
fn test_the_bots_own_changes_keep_the_old_value() ! {
	mut c, mut answers := loaded_client()
	connected(mut c)
	answers.body = message(1, 'edited by the bot')
	assert c.messages.edit(sf(40), sf(1), content: 'edited by the bot')!.content == 'edited by the bot'
	assert c.cache.previous('MESSAGE_UPDATE', message(1, '')).contains('"text 1"')
	answers.body = message(9, 'not cached')
	c.messages.edit(sf(40), sf(9), content: 'not cached')!
	assert c.cache.previous('MESSAGE_UPDATE', message(9, '')) == ''
	c.messages.delete(sf(40), sf(1), '')!
	c.messages.delete_bulk(sf(40), [sf(2), sf(3)], '')!
	assert c.cache.messages(sf(40)).len == 3

	answers.body = '{"id":"40","type":0,"guild_id":"30","name":"new"}'
	c.channels.edit(sf(40), name: 'new')!
	assert (c.cache.channel(sf(40)) or { discord.Channel{} }).name or { '' } == 'old-channel'
	c.channels.delete(sf(40), '')!
	assert c.cache.channel(sf(40)) != none
	answers.body = '{"id":"41","type":11,"guild_id":"30","name":"new"}'
	c.threads.edit(sf(41), name: 'new')!
	assert (c.cache.channel(sf(41)) or { discord.Channel{} }).name or { '' } == 'old-thread'

	answers.body = '{"id":"50","name":"new"}'
	c.roles.edit(sf(30), sf(50), name: 'new')!
	c.roles.delete(sf(30), sf(50), '')!
	answers.body = '[{"id":"50","name":"new"}]'
	c.roles.edit_positions(sf(30), [], '')!
	assert (c.cache.role(sf(30), sf(50)) or { discord.Role{} }).name == 'old-role'

	answers.body = '{"user":{"id":"7","username":"ana"},"nick":"new","roles":[]}'
	c.members.edit(sf(30), sf(7))!
	c.members.kick(sf(30), sf(7), '')!
	c.members.ban(sf(30), sf(7), 0, '')!
	answers.body = '{"banned_users":["7"],"failed_users":[]}'
	c.bans.bulk_create(sf(30), [sf(7)], 0, '')!
	assert (c.cache.member(sf(30), sf(7)) or { discord.Member{} }).nick or { '' } == 'old-nick'

	answers.body = '{"id":"60","guild_id":"30","channel_id":"46","topic":"new","privacy_level":2}'
	c.stages.edit(sf(46), topic: 'new')!
	c.stages.delete(sf(46), '')!
	assert (c.cache.stage_instance(sf(46)) or { discord.StageInstance{} }).topic == 'old-topic'

	answers.body = '{"id":"30","name":"New name","owner_id":"1"}'
	c.guilds.edit(sf(30), name: 'New name')!
	c.guilds.leave(sf(30))!
	assert (c.cache.guild(sf(30)) or { discord.Guild{} }).name == 'Old name'
}

// Without the intent, or for a guild of another process, no event will come: the answer counts.
fn test_changes_the_gateway_will_not_bring_are_cached_at_once() ! {
	mut c, mut answers := loaded_client()
	connected(mut c)
	// GUILD_EXPRESSIONS is not among the intents.
	answers.body = '{"id":"70","name":"new_emoji"}'
	c.emojis.edit(sf(30), sf(70), name: 'new_emoji')!
	assert c.cache.emojis(sf(30)).map(it.name or { '' }) == ['new_emoji']
	c.intents.set(.guild_expressions)
	answers.body = '{"id":"71","name":"another"}'
	c.emojis.create(sf(30), 'another', discord.File{}, [], '')!
	c.emojis.delete(sf(30), sf(70), '')!
	assert c.cache.emojis(sf(30)).map(it.name or { '' }) == ['new_emoji']

	// Guild 30 is on shard 0 of 1; with a range that lacks its shard, nothing arrives.
	c.shards = []
	answers.body = message(1, 'edited')
	c.messages.edit(sf(40), sf(1), content: 'edited')!
	assert (c.cache.message(sf(40), sf(1)) or { discord.Message{} }).content == 'edited'
	c.messages.delete(sf(40), sf(1), '')!
	assert c.cache.message(sf(40), sf(1)) == none
}
