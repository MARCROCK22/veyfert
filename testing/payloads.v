module testing

import json2
import veyfert.discord

// The payloads come from user 7 ("ana"), a member of guild 30 with no roles or permissions, in
// channel 300, where the bot has every permission, the way Discord sends them. Each builder
// takes `From` to change who sends it and the permissions involved.

// From is who sends a payload. By default it is ana, and the bot has every permission in the
// channel, so commands with @[BotPerms] run; lower `bot_permissions` to test the refusal.
@[params]
pub struct From {
pub:
	user_id            string = '7'
	username           string = 'ana'
	roles              []string // the member's role IDs
	member_permissions discord.Permissions = discord.no_permissions()  // the member's, in the channel
	bot_permissions    discord.Permissions = discord.all_permissions() // the bot's, in the channel
}

fn (f From) user() string {
	return '{"id":"${f.user_id}","username":${json2.encode(f.username)}}'
}

// interaction wraps `body`, the interaction's data and, for components, its message, with the
// place, the member and the permissions of `from`.
fn interaction(id int, kind discord.InteractionType, body string, from From) string {
	return '{"id":"${id}","application_id":"1","type":${int(kind)},"token":"token","guild_id":"30","channel_id":"300","member":{"user":${from.user()},"roles":${json2.encode(from.roles)},"permissions":"${from.member_permissions.wire()}"},"app_permissions":"${from.bot_permissions.wire()}","locale":"en-US",${body}}'
}

// command_interaction is a slash command; `options` is the JSON array of its options, such as
// '[{"name":"text","type":3,"value":"hi"}]'.
pub fn command_interaction(name string, options string, from From) string {
	return interaction(100, .application_command, '"data":{"id":"5","name":"${name}","type":1,"options":${options}}',
		from)
}

// component_interaction is a click, or a pick of `values`, on a component of message 200.
pub fn component_interaction(custom_id string, values []string, from From) string {
	return interaction(101, .message_component, '"message":{"id":"200","channel_id":"300","author":{"id":"1","username":"bot"},"content":"","timestamp":""},"data":{"custom_id":"${custom_id}","component_type":2,"values":${json2.encode(values)}}',
		from)
}

// modal_submit is a modal sent with `values`, input custom_id to text.
pub fn modal_submit(custom_id string, values map[string]string, from From) string {
	mut inputs := []string{}
	for id, value in values {
		inputs << '{"type":18,"component":{"type":4,"custom_id":"${id}","value":${json2.encode(value)}}}'
	}
	return interaction(102, .modal_submit, '"data":{"custom_id":"${custom_id}","components":[${inputs.join(',')}]}',
		from)
}

// TargetUser is whom an option or a user menu points to: by default bo, user 8, a member with no
// roles or permissions.
@[params]
pub struct TargetUser {
pub:
	user_id     string = '8'
	username    string = 'bo'
	bot         bool
	roles       []string // the member's role IDs
	permissions discord.Permissions = discord.no_permissions() // the member's, in the channel
	outside     bool // not in the server, so Discord sends the user without a member
}

// CommandOption is an option of a slash command with what it points to, as Discord sends both.
// `value_option`, `user_option`, `role_option`, `channel_option`, `attachment_option`,
// `sub_option` and `group_option` build it.
pub struct CommandOption {
	kind    discord.ApplicationCommandOptionType
	name    string
	value   string // JSON; '' in subcommands and groups
	options []CommandOption
	// resolved is the JSON of what the option points to: by kind, such as 'users', then by ID.
	resolved map[string]map[string]string
}

pub type OptionValue = bool | f64 | i64 | int | string

// value_option is a text, a whole number, a number or a boolean: `value_option('days', 3)`. The
// value of a number option needs its decimal point: `3.0`.
pub fn value_option(name string, value OptionValue) CommandOption {
	kind, text := match value {
		bool { discord.ApplicationCommandOptionType.boolean, value.str() }
		f64 { discord.ApplicationCommandOptionType.number, value.str() }
		i64 { discord.ApplicationCommandOptionType.integer, value.str() }
		int { discord.ApplicationCommandOptionType.integer, value.str() }
		string { discord.ApplicationCommandOptionType.string, json2.encode(value) }
	}
	return CommandOption{
		kind:  kind
		name:  name
		value: text
	}
}

// user_option is a user picked in an option, which can be a `discord.User` or `discord.Member`.
pub fn user_option(name string, target TargetUser) CommandOption {
	return CommandOption{
		kind:     .user
		name:     name
		value:    '"${target.user_id}"'
		resolved: target.resolved()
	}
}

// role_option is a role picked in an option; only its `id` is needed.
pub fn role_option(name string, role discord.Role) CommandOption {
	return picked(.role, name, 'roles', role.id, json2.encode(role))
}

// channel_option is a channel picked in an option; only its `id` is needed.
pub fn channel_option(name string, channel discord.Channel) CommandOption {
	return picked(.channel, name, 'channels', channel.id, json2.encode(channel))
}

// attachment_option is a file sent in an option; only its `id` is needed.
pub fn attachment_option(name string, file discord.Attachment) CommandOption {
	return picked(.attachment, name, 'attachments', file.id, json2.encode(file))
}

fn picked(kind discord.ApplicationCommandOptionType, name string, group string, id discord.Snowflake, body string) CommandOption {
	return CommandOption{
		kind:     kind
		name:     name
		value:    '"${id}"'
		resolved: {
			group: {
				id.str(): body
			}
		}
	}
}

// mentionable is a `user_option` or a `role_option` for an option that takes both.
pub fn (o CommandOption) mentionable() CommandOption {
	return CommandOption{
		...o
		kind: .mentionable
	}
}

// sub_option is the subcommand that runs, with its options.
pub fn sub_option(name string, options ...CommandOption) CommandOption {
	return CommandOption{
		kind:    .sub_command
		name:    name
		options: options
	}
}

// group_option is the group of the subcommand that runs.
pub fn group_option(name string, sub CommandOption) CommandOption {
	return CommandOption{
		kind:    .sub_command_group
		name:    name
		options: [sub]
	}
}

fn (o CommandOption) json() string {
	content := if o.kind in [.sub_command, .sub_command_group] {
		'"options":[${o.options.map(it.json()).join(',')}]'
	} else {
		'"value":${o.value}'
	}
	return '{"name":"${o.name}","type":${int(o.kind)},${content}}'
}

// add_resolved puts what an option and those inside it point to in `all`.
fn (o CommandOption) add_resolved(mut all map[string]map[string]string) {
	for group, items in o.resolved {
		for id, body in items {
			all[group][id] = body
		}
	}
	for inner in o.options {
		inner.add_resolved(mut all)
	}
}

fn (t TargetUser) resolved() map[string]map[string]string {
	mut all := {
		'users': {
			t.user_id: '{"id":"${t.user_id}","username":${json2.encode(t.username)},"bot":${t.bot}}'
		}
	}
	if !t.outside {
		all['members'] = {
			t.user_id: '{"roles":${json2.encode(t.roles)},"permissions":"${t.permissions.wire()}"}'
		}
	}
	return all
}

fn resolved_json(all map[string]map[string]string) string {
	mut groups := []string{}
	for group, items in all {
		mut list := []string{}
		for id, body in items {
			list << '"${id}":${body}'
		}
		groups << '"${group}":{${list.join(',')}}'
	}
	return '{${groups.join(',')}}'
}

// command_with is a slash command whose options bring what they point to: users, members, roles,
// channels and files.
//
//   testing.command_with('ban', [
//       testing.user_option('user', user_id: '8', roles: ['50']),
//       testing.value_option('reason', 'spam'),
//   ])
pub fn command_with(name string, options []CommandOption, from From) string {
	mut all := map[string]map[string]string{}
	for o in options {
		o.add_resolved(mut all)
	}
	return interaction(100, .application_command, '"data":{"id":"5","name":"${name}","type":1,"options":[${options.map(it.json()).join(',')}],"resolved":${resolved_json(all)}}',
		from)
}

// autocomplete_interaction is someone typing in an option with autocomplete. `options` is the
// JSON array of the options so far, with `"focused":true` on the one being typed, such as
// '[{"name":"text","type":3,"value":"ru","focused":true}]'.
pub fn autocomplete_interaction(name string, options string, from From) string {
	return interaction(103, .application_command_autocomplete, '"data":{"id":"5","name":"${name}","type":1,"options":${options}}',
		from)
}

// user_menu is a user context menu command run on `target`; `testing.TargetUser{}` is bo.
pub fn user_menu(name string, target TargetUser, from From) string {
	return interaction(105, .application_command, '"data":{"id":"7","name":"${name}","type":2,"target_id":"${target.user_id}","resolved":${resolved_json(target.resolved())}}',
		from)
}

struct Target {
	id string
}

// message_menu is a message context menu command run on `message`, the JSON of a message such
// as `message_create`'s.
pub fn message_menu(name string, message string, from From) string {
	target := json2.decode[Target](message) or {
		panic('veyfert.testing: message_menu needs the JSON of a message with an "id": ${err}')
	}
	return interaction(104, .application_command, '"data":{"id":"6","name":"${name}","type":3,"target_id":"${target.id}","resolved":{"messages":{"${target.id}":${message}}}}',
		from)
}

// message_create is a message, from ana unless `from` says otherwise, for prefix commands and
// listeners. Messages carry no permissions: `from`'s permissions do not apply.
pub fn message_create(content string, from From) string {
	return '{"id":"400","channel_id":"300","guild_id":"30","author":${from.user()},"member":{"roles":${json2.encode(from.roles)}},"content":${json2.encode(content)},"timestamp":"2026-01-01T00:00:00+00:00","mentions":[]}'
}
