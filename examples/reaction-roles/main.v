module main

import json2
import os
import sync
import veyfert
import veyfert.discord

// Reaction roles: members take a role by reacting to a message, and leave it by taking the reaction
// back. /reaction-role add ties an emoji of any message to a role. examples/role-menu does the same with
// a menu, which newer servers prefer.
//
// Run it from the folder that contains veyfert:
//   DISCORD_TOKEN=... GUILD_ID=... v -path "@vlib|@vmodules|$PWD" run veyfert/examples/reaction-roles
// The bot needs Manage Roles, Add Reactions and Read Message History, and its own role above the ones it
// gives. ROLES_FILE chooses the file that keeps them (reaction-roles.json by default).

// Roles holds the role of each emoji, by message. Commands and listeners run on several threads, so a
// mutex guards it, and every change is written to the file while it is held.
@[heap]
struct Roles {
	path string
mut:
	mu       &sync.Mutex = sync.new_mutex()
	messages map[string]map[string]discord.Snowflake
}

fn load_roles(path string) !&Roles {
	mut roles := &Roles{
		path: path
	}
	if os.exists(path) {
		roles.messages = json2.decode[map[string]map[string]discord.Snowflake](os.read_file(path)!)!
	}
	return roles
}

fn (r &Roles) save() ! {
	os.write_file('${r.path}.tmp', json2.encode(r.messages))!
	os.mv('${r.path}.tmp', r.path)!
}

fn (mut r Roles) set(message_id discord.Snowflake, emoji string, role_id discord.Snowflake) ! {
	r.mu.lock()
	defer {
		r.mu.unlock()
	}
	mut roles := (r.messages[message_id.str()] or { map[string]discord.Snowflake{} }).clone()
	roles[emoji] = role_id
	r.messages[message_id.str()] = roles.clone()
	r.save()!
}

// forget drops an emoji of a message, or all of them with '', and tells whether there was any.
fn (mut r Roles) forget(message_id discord.Snowflake, emoji string) !bool {
	r.mu.lock()
	defer {
		r.mu.unlock()
	}
	mut roles := (r.messages[message_id.str()] or { return false }).clone()
	if emoji != '' && emoji !in roles {
		return false
	}
	roles.delete(emoji)
	if emoji == '' || roles.len == 0 {
		r.messages.delete(message_id.str())
	} else {
		r.messages[message_id.str()] = roles.clone()
	}
	r.save()!
	return true
}

fn (mut r Roles) of(message_id discord.Snowflake, emoji string) ?discord.Snowflake {
	r.mu.lock()
	defer {
		r.mu.unlock()
	}
	roles := (r.messages[message_id.str()] or { return none }).clone()
	return roles[emoji] or { return none }
}

// parse_link reads the link of a message of this server, from "Copy Message Link".
fn parse_link(link string, guild_id discord.Snowflake) !(discord.Snowflake, discord.Snowflake) {
	ids := link.trim_space().all_after('/channels/').split('/')
	if ids.len != 3 || ids[0] != guild_id.str() {
		return error('Give me the link of a message of this server: right-click it, then Copy Message Link.')
	}
	return discord.Snowflake.parse(ids[1])!, discord.Snowflake.parse(ids[2])!
}

@[veyfert.Declare(name: 'add', description: 'Gives a role to whoever reacts to a message')]
struct AddRole {
	roles &Roles
mut:
	message string       @[veyfert.Desc: 'The link of the message']
	emoji   string       @[veyfert.Desc: 'The emoji to react with'; veyfert.MaxLength: 100]
	role    discord.Role @[veyfert.Desc: 'The role it gives']
}

fn (a AddRole) run(mut ctx veyfert.CommandContext) ! {
	guild := ctx.guild()!
	channel_id, message_id := parse_link(a.message, guild.id) or {
		ctx.write(content: err.msg(), ephemeral: true)!
		return
	}
	// Nobody may give away a role that they could not give by hand.
	mut c := ctx.client
	author := ctx.author()
	mine := c.members.highest_role(guild.id, c.bot_id()!)!
	theirs := c.members.highest_role(guild.id, author.id)!
	if a.role.managed || a.role.id == guild.id || !mine.is_above(a.role) {
		ctx.write(
			content:   'I cannot give ${a.role.mention()}: it must be below my own role.'
			ephemeral: true
		)!
		return
	}
	if author.id != guild.owner_id && !theirs.is_above(a.role) {
		ctx.write(content: '${a.role.mention()} is not below your highest role.', ephemeral: true)!
		return
	}
	emoji := discord.parse_emoji(a.emoji.trim_space())
	c.reactions.add(channel_id, message_id, emoji.reaction()) or {
		ctx.write(content: 'I could not react to that message: ${err.msg()}', ephemeral: true)!
		return
	}
	mut roles := a.roles
	roles.set(message_id, emoji.reaction(), a.role.id)!
	ctx.write(
		content:   'Whoever reacts with ${emoji.mention()} gets ${a.role.mention()}.'
		ephemeral: true
	)!
}

@[veyfert.Declare(name: 'remove', description: 'Stops giving a role for a reaction')]
struct RemoveRole {
	roles &Roles
mut:
	message string @[veyfert.Desc: 'The link of the message']
	emoji   string @[veyfert.Desc: 'The emoji'; veyfert.MaxLength: 100]
}

fn (r RemoveRole) run(mut ctx veyfert.CommandContext) ! {
	guild_id := ctx.guild_id() or { return }
	channel_id, message_id := parse_link(r.message, guild_id) or {
		ctx.write(content: err.msg(), ephemeral: true)!
		return
	}
	emoji := discord.parse_emoji(r.emoji.trim_space())
	mut roles := r.roles
	if !roles.forget(message_id, emoji.reaction())! {
		ctx.write(content: 'That emoji gives no role there.', ephemeral: true)!
		return
	}
	// The message may be gone, and that is fine.
	ctx.client.reactions.delete_own(channel_id, message_id, emoji.reaction()) or {}
	ctx.write(
		content:   '${emoji.mention()} gives no role any more. Whoever has it keeps it.'
		ephemeral: true
	)!
}

@[veyfert.Contexts('guild')]
@[veyfert.Declare(name: 'reaction-role', description: 'Roles that members take by reacting')]
@[veyfert.Perms('manage_roles')]
struct ReactionRole {
mut:
	add    AddRole    @[veyfert.Sub]
	remove RemoveRole @[veyfert.Sub]
}

fn main() {
	path := os.getenv_opt('ROLES_FILE') or { 'reaction-roles.json' }
	mut bot := veyfert.new_client(
		token:   os.getenv('DISCORD_TOKEN')
		intents: .guilds | .guild_messages | .guild_message_reactions
	)
	add_roles(mut bot, path) or { panic('cannot read ${path}: ${err}') }
	guild_id := os.getenv('GUILD_ID')
	bot.upload_commands(
		guild_id:   if guild_id != '' { discord.Snowflake.parse(guild_id)! } else { none }
		cache_path: '.veyfert/reaction-roles.json'
	)!
	bot.run()!
}

fn add_roles(mut bot veyfert.Client, path string) ! {
	mut roles := load_roles(path)!
	bot.commands.add(ReactionRole{
		add:    AddRole{
			roles: roles
		}
		remove: RemoveRole{
			roles: roles
		}
	})
	bot.on[discord.MessageReactionAdd](fn [mut roles] (e discord.MessageReactionAdd, mut c veyfert.Client) ! {
		guild_id := e.guild_id or { return }
		role_id := roles.of(e.message_id, e.emoji.reaction()) or { return }
		if e.user_id != c.bot_id()! {
			c.members.add_role(guild_id, e.user_id, role_id, 'Reacted to a message')!
		}
	})
	bot.on[discord.MessageReactionRemove](fn [mut roles] (e discord.MessageReactionRemove, mut c veyfert.Client) ! {
		guild_id := e.guild_id or { return }
		role_id := roles.of(e.message_id, e.emoji.reaction()) or { return }
		if e.user_id != c.bot_id()! {
			c.members.remove_role(guild_id, e.user_id, role_id, 'Took the reaction back')!
		}
	})
	bot.on[discord.MessageDelete](fn [mut roles] (e discord.MessageDelete, mut _ veyfert.Client) ! {
		roles.forget(e.id, '')!
	})
}
