module testing

import json2
import time
import veyfert
import veyfert.discord

@[veyfert.Declare(name: 'ping', description: 'Answers pong')]
struct Ping {}

fn (p Ping) run(mut ctx veyfert.CommandContext) ! {
	ctx.write(content: 'pong')!
}

fn test_a_bot_runs_against_the_fake_gateway_and_api() ! {
	mut gw := start_gateway(31960, ['30'])!
	mut api := new_transport()
	mut bot := client(gw, api)
	bot.commands.add(Ping{})
	spawn fn [mut bot] () {
		bot.run() or {}
	}()
	assert gw.wait_identified(2 * time.second)
	gw.dispatch('INTERACTION_CREATE', command_interaction('ping', '[]'))!
	reply := api.wait(1, 2 * time.second) or { panic('no reply') }
	assert reply.url.ends_with('/interactions/100/token/callback')
	assert reply.body == '{"type":4,"data":{"content":"pong"}}'
	// The guild arrived and the cache has it.
	assert bot.cache.channels(discord.Snowflake{30}).len == 1
	bot.stop()
}

fn test_the_transport_answers_in_turn() ! {
	mut api := new_transport(Response{
		body: '{"id":"1","username":"first"}'
	}, Response{
		body: '{"id":"2","username":"second"}'
	})
	mut bot := client(none, api)
	assert bot.users.fetch(discord.Snowflake{1})!.username == 'first'
	assert bot.users.fetch(discord.Snowflake{2})!.username == 'second'
	assert bot.users.fetch(discord.Snowflake{3})!.username == 'second'
	assert api.requests().len == 3
}

fn test_payloads_decode_as_discord_sends_them() ! {
	mut api := new_transport()
	mut bot := client(none, api)
	bot.commands.add(Ping{})
	bot.handle_interaction(command_interaction('ping', '[]'))
	assert api.requests().len == 1
	assert message_create('hi').contains('"content":"hi"')
	assert modal_submit('form', {
		'text': 'hello'
	}).contains('"custom_id":"text","value":"hello"')
	assert component_interaction('x', ['a']).contains('"values":["a"]')
}

@[veyfert.BotPerms('ban_members')]
@[veyfert.Declare(name: 'ban', description: 'Needs to ban')]
struct Ban {}

fn (b Ban) run(mut ctx veyfert.CommandContext) ! {
	ctx.write(content: 'banned')!
}

fn test_the_bot_has_every_permission_unless_a_test_lowers_them() {
	mut bot := client(none, new_transport())
	bot.commands.add(Ban{})
	assert bot.handle_http(command_interaction('ban', '[]'), time.second).body.contains('banned')
	refused := bot.handle_http(command_interaction('ban', '[]', bot_permissions: .send_messages),
		time.second)
	assert refused.body.contains('I need these permissions here: ban_members.')
}

@[veyfert.Declare(name: 'whoami', description: 'Says who runs it')]
struct WhoAmI {}

fn (w WhoAmI) run(mut ctx veyfert.CommandContext) ! {
	user := ctx.author()
	member := ctx.member() or { return error('no member') }
	ctx.write(
		content: '${user.username}:${user.id}:${member.roles.map(it.str()).join(',')}:${member.permissions or {
			''
		}}'
	)!
}

fn test_from_changes_who_sends_a_payload() {
	mut bot := client(none, new_transport())
	bot.commands.add(WhoAmI{})
	assert bot.handle_http(command_interaction('whoami', '[]'), time.second).body.contains('"content":"ana:7::0"')
	other := bot.handle_http(command_interaction('whoami', '[]',
		user_id:            '8'
		username:           'bo'
		roles:              ['50', '51']
		member_permissions: .manage_messages
	), time.second)
	assert other.body.contains('"content":"bo:8:50,51:8192"')
}

@[veyfert.Declare(name: 'pick', description: 'Picks a fruit')]
struct Pick {
mut:
	fruit string @[veyfert.Autocomplete; veyfert.Desc: 'A fruit']
}

fn (p Pick) run(mut ctx veyfert.CommandContext) ! {
	ctx.write(content: p.fruit)!
}

fn (p Pick) autocomplete(mut ctx veyfert.AutocompleteContext) ! {
	ctx.respond(['apple', 'apricot', 'banana'].filter(it.starts_with(ctx.value)).map(veyfert.Choice{
		name:  it
		value: it
	}))!
}

fn test_autocomplete_and_message_menu_payloads() {
	mut bot := client(none, new_transport())
	bot.commands.add(Pick{})
	bot.commands.add(CountWords{})
	typed := bot.handle_http(autocomplete_interaction('pick', '[{"name":"fruit","type":3,"value":"ap","focused":true}]'),
		time.second)
	assert typed.body.contains('"type":8') && typed.body.contains('"apple"')
		&& typed.body.contains('"apricot"') && !typed.body.contains('banana')
	counted := bot.handle_http(message_menu('Count words', message_create('one two three',
		user_id:  '8'
		username: 'bo'
	)), time.second)
	assert counted.body.contains('"content":"3 words by bo"')
}

@[veyfert.MessageMenu('Count words')]
struct CountWords {}

fn (c CountWords) run(mut ctx veyfert.CommandContext) ! {
	msg := ctx.target_message() or { return error('no target') }
	ctx.write(content: '${msg.content.fields().len} words by ${msg.author.username}')!
}

@[veyfert.Declare(name: 'give', description: 'Takes an option of every kind that points to something')]
struct Give {
mut:
	user   discord.User         @[veyfert.Desc: 'A user']
	member ?discord.Member      @[veyfert.Desc: 'A member']
	role   ?discord.Role        @[veyfert.Desc: 'A role']
	place  ?discord.Channel     @[veyfert.Desc: 'A channel']
	thing  ?discord.Mentionable @[veyfert.Desc: 'Someone or a role']
	file   ?discord.Attachment  @[veyfert.Desc: 'A file']
	reason ?string              @[veyfert.Desc: 'Why']
	days   ?int                 @[veyfert.Desc: 'How many days']
	ratio  ?f64                 @[veyfert.Desc: 'A ratio']
	quiet  bool                 @[veyfert.Desc: 'Without a message']
}

fn (g Give) run(mut ctx veyfert.CommandContext) ! {
	mut out := ['${g.user.username} ${g.user.bot}']
	if m := g.member {
		out << '${(m.user or { discord.User{} }).username} ${m.roles} ${m.permissions or { '' }}'
	}
	if r := g.role {
		out << '${r.name} ${r.position}'
	}
	if ch := g.place {
		out << '${ch.name or { '' }} ${ch.kind}'
	}
	if t := g.thing {
		out << (t.role or { discord.Role{} }).name + (t.user or { discord.User{} }).username
	}
	if f := g.file {
		out << f.filename
	}
	out << '${g.reason or { '' }} ${g.days or { 0 }} ${g.ratio or { 0.0 }} ${g.quiet}'
	ctx.write(content: out.join('|'))!
}

@[veyfert.Declare(name: 'items', description: 'Things')]
struct Items {
mut:
	give Give @[veyfert.Sub]
}

@[veyfert.Declare(name: 'shop', description: 'A shop')]
struct Shop {
mut:
	items Items @[veyfert.Sub]
}

fn test_options_bring_what_they_point_to() {
	mut bot := client(none, new_transport())
	bot.commands.add(Give{})
	bot.commands.add(Shop{})
	mods := discord.Role{
		id:       discord.Snowflake{50}
		name:     'mods'
		position: 4
	}
	options := [
		user_option('user', bot: true),
		user_option('member',
			user_id:     '9'
			username:    'cy "c"'
			roles:       ['50']
			permissions: .ban_members
		),
		role_option('role', mods),
		channel_option('place', discord.Channel{
			id:   discord.Snowflake{301}
			name: 'lounge'
			kind: .guild_voice
		}),
		role_option('thing', mods).mentionable(),
		attachment_option('file', discord.Attachment{
			id:       discord.Snowflake{70}
			filename: 'a.png'
		}),
		value_option('reason', 'he said "no"'),
		value_option('days', 3),
		value_option('ratio', 0.5),
		value_option('quiet', true),
	]
	expected := json2.encode('bo true|cy "c" [50] 4|mods 4|lounge guild_voice|mods|a.png|he said "no" 3 0.5 true')
	given := bot.handle_http(command_with('give', options), time.second)
	assert given.body.contains(expected), given.body
	nested := bot.handle_http(command_with('shop', [
		group_option('items', sub_option('give', ...options)),
	]), time.second)
	assert nested.body.contains(expected), nested.body
}

fn test_a_mentionable_option_can_be_a_user_and_a_user_can_be_outside() {
	mut bot := client(none, new_transport())
	bot.commands.add(Give{})
	given := bot.handle_http(command_with('give', [
		user_option('user', user_id: '9', username: 'gone', outside: true),
		user_option('thing', TargetUser{}).mentionable(),
		value_option('quiet', false),
	]), time.second)
	assert given.body.contains('gone false|bo| 0 0.0 false'), given.body
	payload := json2.decode[discord.Interaction](command_with('give', [
		user_option('user', user_id: '9', username: 'gone', outside: true),
	])) or { panic(err) }
	resolved := (payload.data or { discord.InteractionData{} }).resolved or { discord.Resolved{} }
	assert resolved.users.len == 1 && resolved.members.len == 0
}

@[veyfert.Declare(name: 'inspect', description: 'Reads the target of a user menu')]
@[veyfert.UserMenu('Inspect')]
struct Inspect {}

fn (i Inspect) run(mut ctx veyfert.CommandContext) ! {
	user := ctx.target_user() or { return error('no target') }
	member := ctx.resolved().members[user.id.str()] or { discord.Member{} }
	ctx.write(content: '${ctx.author().username} on ${user.username} ${member.roles}')!
}

fn test_a_user_menu_payload() {
	mut bot := client(none, new_transport())
	bot.commands.add(Inspect{})
	assert bot.handle_http(user_menu('Inspect', TargetUser{}), time.second).body.contains('"content":"ana on bo []"')
	other := bot.handle_http(user_menu('Inspect', TargetUser{
		user_id:  '9'
		username: 'cy'
		roles:    ['50']
	}, username: 'eve'), time.second)
	assert other.body.contains('"content":"eve on cy [50]"')
}
