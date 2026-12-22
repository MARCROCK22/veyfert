module main

import json2
import os
import sync
import time
import veyfert
import veyfert.discord

// Temporary voice channels: whoever joins the hub channel gets a voice channel of their own, and is
// moved there. /voice renames it, limits it or locks it. The channel goes when everybody leaves.
//
// Run it from the folder that contains veyfert:
//   DISCORD_TOKEN=... HUB_CHANNEL_ID=... v -path "@vlib|@vmodules|$PWD" run veyfert/examples/temp-voice
// HUB_CHANNEL_ID is the voice channel to join. The bot needs Manage Channels, Manage Roles, Move
// Members and Connect in its category; it needs no privileged intents. ROOMS_FILE chooses the file
// that keeps the open channels (rooms.json by default), so that a restart does not leave them behind.

const hub_id = discord.Snowflake.parse(os.getenv('HUB_CHANNEL_ID')) or { discord.Snowflake{} }

// Rooms knows who owns each open channel. Commands and listeners run on several threads, so a mutex
// guards it.
@[heap]
struct Rooms {
	path string
mut:
	mu     &sync.Mutex = sync.new_mutex()
	owners map[string]discord.Snowflake // by channel ID
}

fn load_rooms(path string) !&Rooms {
	mut rooms := &Rooms{
		path: path
	}
	if os.exists(path) {
		rooms.owners = json2.decode[map[string]discord.Snowflake](os.read_file(path)!)!
	}
	return rooms
}

// set gives a channel an owner; with none, it forgets the channel.
fn (mut r Rooms) set(channel_id discord.Snowflake, owner ?discord.Snowflake) ! {
	r.mu.lock()
	defer {
		r.mu.unlock()
	}
	if user_id := owner {
		r.owners[channel_id.str()] = user_id
	} else {
		r.owners.delete(channel_id.str())
	}
	os.write_file('${r.path}.tmp', json2.encode(r.owners))!
	os.mv('${r.path}.tmp', r.path)!
}

fn (mut r Rooms) has(channel_id discord.Snowflake) bool {
	r.mu.lock()
	defer {
		r.mu.unlock()
	}
	return channel_id.str() in r.owners
}

fn (mut r Rooms) of(user_id discord.Snowflake) ?discord.Snowflake {
	r.mu.lock()
	defer {
		r.mu.unlock()
	}
	for id, owner in r.owners {
		if owner == user_id {
			return discord.Snowflake.parse(id) or { return none }
		}
	}
	return none
}

// moved handles someone who joined, changed or left a voice channel.
fn (mut r Rooms) moved(e discord.VoiceStateUpdate, mut c veyfert.Client) ! {
	guild_id := e.guild_id or { return }
	now := e.channel_id or { discord.Snowflake{} } // zero: they left
	before := (e.old or { discord.VoiceState{} }).channel_id or { discord.Snowflake{} }
	if now == before {
		return // they muted themselves, or turned the camera on
	}
	if r.has(before) {
		r.close_if_empty(guild_id, before, mut c)!
	}
	if now == hub_id {
		r.open(guild_id, e.user_id, mut c)!
	}
}

// open moves someone to their channel, which it creates unless they have one.
fn (mut r Rooms) open(guild_id discord.Snowflake, user_id discord.Snowflake, mut c veyfert.Client) ! {
	room_id := r.of(user_id) or {
		hub := c.channels.fetch(hub_id)!
		mut allowed := discord.no_permissions()
		allowed.set(.view_channel | .connect | .move_members)
		// The permissions of the hub, plus the owner's: theirs count even if they lock the channel.
		mut overwrites := hub.permission_overwrites.filter(it.id != user_id)
		overwrites << discord.Overwrite{
			id:    user_id
			kind:  .member
			allow: allowed.wire()
			deny:  '0'
		}
		member := c.members.fetch(guild_id, user_id)!
		room := c.channels.create(guild_id,
			name:                  "${member.display_name()}'s channel"
			kind:                  .guild_voice
			parent_id:             hub.parent_id
			permission_overwrites: overwrites
			reason:                'Temporary channel'
		)!
		r.set(room.id, user_id)!
		room.id
	}
	c.members.edit(guild_id, user_id,
		channel_id: discord.Nullable[discord.Snowflake]{
			value: room_id
		}
	) or {
		// They left before the channel was ready.
		r.close_if_empty(guild_id, room_id, mut c)!
	}
}

fn (mut r Rooms) close_if_empty(guild_id discord.Snowflake, room_id discord.Snowflake, mut c veyfert.Client) ! {
	for state in c.cache.voice_states(guild_id) {
		if state.channel_id or { continue } == room_id {
			return
		}
	}
	r.set(room_id, none)!
	c.channels.delete(room_id, 'Everybody left') or {
		c.logger.warn('channel ${room_id} was not deleted: ${err}')
	}
}

// OwnsRoom is a guard: it finds the channel of whoever runs the command, and leaves it for `run`.
struct OwnsRoom {
	rooms &Rooms
mut:
	id discord.Snowflake
}

fn (mut g OwnsRoom) check(mut ctx veyfert.CommandContext) ! {
	mut rooms := g.rooms
	g.id = rooms.of(ctx.author().id) or {
		return veyfert.deny('You have no channel. Join <#${hub_id}> to get one.')
	}
}

@[veyfert.Declare(name: 'name', description: 'Renames your channel')]
struct RenameRoom {
mut:
	room OwnsRoom
	// Discord lets a channel change its name twice every ten minutes.
	limit veyfert.Cooldown = veyfert.cooldown(2, 10 * time.minute)
	name  string @[veyfert.Desc: 'The new name'; veyfert.MaxLength: 100]
}

fn (r RenameRoom) run(mut ctx veyfert.CommandContext) ! {
	ctx.client.channels.edit(r.room.id, name: r.name)!
	ctx.write(content: 'Your channel is now called **${r.name}**.', ephemeral: true)!
}

@[veyfert.Declare(name: 'limit', description: 'Sets how many people fit in your channel')]
struct LimitRoom {
mut:
	room   OwnsRoom
	people int @[veyfert.Desc: 'How many; 0 for no limit'; veyfert.Max: 99; veyfert.Min: 0]
}

fn (l LimitRoom) run(mut ctx veyfert.CommandContext) ! {
	ctx.client.channels.edit(l.room.id, user_limit: l.people)!
	text := if l.people == 0 {
		'Your channel has no limit now.'
	} else {
		'Up to ${l.people} people fit in your channel now.'
	}
	ctx.write(content: text, ephemeral: true)!
}

@[veyfert.Declare(name: 'lock', description: 'Keeps more people from joining your channel, or lets them again')]
struct LockRoom {
mut:
	room   OwnsRoom
	locked bool @[veyfert.Desc: 'Whether to lock it']
}

fn (l LockRoom) run(mut ctx veyfert.CommandContext) ! {
	guild_id := ctx.guild_id() or { return }
	room := ctx.client.channels.fetch(l.room.id)!
	// The role @everyone has the ID of the server. Its other permissions stay as they are.
	mut allow := discord.no_permissions()
	mut deny := discord.no_permissions()
	for overwrite in room.permission_overwrites {
		if overwrite.id == guild_id {
			allow = discord.Permissions.parse(overwrite.allow)
			deny = discord.Permissions.parse(overwrite.deny)
		}
	}
	if l.locked {
		allow.clear(.connect)
		deny.set(.connect)
	} else {
		deny.clear(.connect)
	}
	ctx.client.channels.set_permission(l.room.id, discord.Overwrite{
		id:    guild_id
		kind:  .role
		allow: allow.wire()
		deny:  deny.wire()
	}, 'Asked by its owner')!
	ctx.write(
		content:   if l.locked { '🔒 Nobody else can join.' } else { '🔓 Everyone can join.' }
		ephemeral: true
	)!
}

@[veyfert.Contexts('guild')]
@[veyfert.Declare(name: 'voice', description: 'Manages your voice channel')]
struct ManageRoom {
mut:
	name  RenameRoom @[veyfert.Sub]
	limit LimitRoom  @[veyfert.Sub]
	lock  LockRoom   @[veyfert.Sub]
}

fn main() {
	if hub_id.is_zero() {
		eprintln('Set HUB_CHANNEL_ID to the ID of the voice channel to join.')
		exit(1)
	}
	path := os.getenv_opt('ROOMS_FILE') or { 'rooms.json' }
	mut bot := veyfert.new_client(
		token:   os.getenv('DISCORD_TOKEN')
		intents: .guilds | .guild_voice_states
		workers: 1 // listeners run one at a time, in the order people move
	)
	add_rooms(mut bot, path) or { panic('cannot read ${path}: ${err}') }
	guild_id := os.getenv('GUILD_ID')
	bot.upload_commands(
		guild_id:   if guild_id != '' { discord.Snowflake.parse(guild_id)! } else { none }
		cache_path: '.veyfert/temp-voice.json'
	)!
	bot.run()!
}

fn add_rooms(mut bot veyfert.Client, path string) !&Rooms {
	mut rooms := load_rooms(path)!
	room := OwnsRoom{
		rooms: rooms
	}
	bot.commands.add(ManageRoom{
		name:  RenameRoom{
			room: room
		}
		limit: LimitRoom{
			room: room
		}
		lock:  LockRoom{
			room: room
		}
	})
	bot.on[discord.VoiceStateUpdate](fn [mut rooms] (e discord.VoiceStateUpdate, mut c veyfert.Client) ! {
		rooms.moved(e, mut c)!
	})
	bot.on[discord.ChannelDelete](fn [mut rooms] (e discord.ChannelDelete, mut _ veyfert.Client) ! {
		if rooms.has(e.id) {
			rooms.set(e.id, none)!
		}
	})
	// After a restart, close the channels that emptied meanwhile.
	bot.on[veyfert.RawGuildCreate](fn [mut rooms] (g veyfert.RawGuildCreate, mut c veyfert.Client) ! {
		for channel in g.channels {
			if rooms.has(channel.id) {
				rooms.close_if_empty(g.id, channel.id, mut c)!
			}
		}
	})
	return rooms
}
