module veyfert

import json2
import time
import veyfert.discord
import veyfert.rest

// Recorder answers every request and keeps it, so tests read what a command sent.
@[heap]
struct Recorder {
mut:
	requests []rest.HttpRequest
}

fn (mut r Recorder) send(req rest.HttpRequest) !rest.HttpResponse {
	r.requests << req
	if req.url.ends_with('/oauth2/applications/@me') {
		return rest.HttpResponse{
			status: 200
			body:   '{"id":"42","name":"app"}'
		}
	}
	return rest.HttpResponse{
		status: 200
		body:   if req.method == .put { '[]' } else { '{}' }
	}
}

fn recording_client() (&Client, &Recorder) {
	mut c := new_client(token: 'test')
	rec := &Recorder{}
	c.rest.transport = rec
	return c, rec
}

// interaction builds an INTERACTION_CREATE from a member of guild 30.
fn interaction(kind discord.InteractionType, data string, app_permissions string) string {
	return '{"id":"10","application_id":"20","type":${int(kind)},"token":"tok","app_permissions":"${app_permissions}","guild_id":"30","channel_id":"40","member":{"user":{"id":"7","username":"ana"},"roles":[],"permissions":"0"},"data":${data}}'
}

fn command(name string, options string) string {
	return interaction(.application_command, '{"id":"1","name":"${name}","type":1,"options":${options}}', '0')
}

// reply reads the content of the last answer a command sent.
fn reply(rec &Recorder) string {
	if rec.requests.len == 0 {
		return '(no reply)'
	}
	body := rec.requests.last().body
	return (json2.decode[Callback[MessagePayload]](body) or { return body }).data.content or { '' }
}

fn ephemeral(rec &Recorder) bool {
	return rec.requests.len > 0 && rec.requests.last().body.contains('"flags":64')
}

enum Order {
	relevance  @[Label: 'Most relevant']
	newest
}

@[Declare(name: 'probe', description: 'Test command')]
struct Probe {
mut:
	limit  ?int                 @[Desc: 'Maximum'; Min: 1; Max: 25]
	text   string               @[Desc: 'What to look for'; MinLength: 2; MaxLength: 50]
	order  ?Order               @[Desc: 'How to sort']
	exact  bool                 @[Desc: 'Exact match']
	who    ?discord.User        @[Desc: 'A user']
	member ?discord.Member      @[Desc: 'A member']
	role   ?discord.Role        @[Desc: 'A role']
	place  ?discord.Channel     @[Channels: 'guild_text,guild_voice'; Desc: 'A channel']
	thing  ?discord.Mentionable @[Desc: 'Someone or a role']
	file   ?discord.Attachment  @[Desc: 'A file'; FileTypes: 'image, .pdf']
	big    ?i64                 @[Desc: 'A big number']
	ratio  ?f64                 @[Desc: 'A ratio']
	topic  ?string              @[Autocomplete; Desc: 'A topic']
}

fn (p Probe) run(mut ctx CommandContext) ! {
	member := p.member or { discord.Member{} }
	place := p.place or { discord.Channel{} }
	thing := p.thing or { discord.Mentionable{} }
	mut out := [p.text, '${p.limit or { -1 }}', '${p.order or { Order.relevance }}', '${p.exact}']
	out << (p.who or { discord.User{} }).username
	out << '${member.nick or { '' }}/${(member.user or { discord.User{} }).username}'
	out << (p.role or { discord.Role{} }).name
	out << place.name or { '' }
	out << (thing.role or { discord.Role{} }).name
	out << (p.file or { discord.Attachment{} }).filename
	out << '${p.big or { 0 }}'
	out << '${p.ratio or { 0.0 }}'
	ctx.write(content: out.join('|'))!
}

fn (p Probe) autocomplete(mut ctx AutocompleteContext) ! {
	ctx.respond([Choice{
		name:  '${ctx.focused}: ${ctx.value}'
		value: ctx.value
	}])!
}

fn test_the_schema_comes_from_the_type() {
	mut c, _ := recording_client()
	c.commands.add(Probe{})
	schema := c.commands.entries[0].json
	assert schema.name == 'probe'
	assert schema.description == 'Test command'
	options := schema.options or { []OptionJson{} }
	// Required options go first, as Discord requires.
	assert options.map(it.name) == ['text', 'exact', 'limit', 'order', 'who', 'member', 'role',
		'place', 'thing', 'file', 'big', 'ratio', 'topic']
	assert options.map(int(it.kind)) == [3, 5, 4, 3, 6, 6, 8, 7, 9, 11, 4, 10, 3]
	text := json2.encode(schema)
	assert text.contains('{"type":3,"name":"text","description":"What to look for","required":true,"min_length":2,"max_length":50}')
	assert text.contains('{"type":4,"name":"limit","description":"Maximum","required":false,"min_value":1,"max_value":25}')
	assert text.contains('"choices":[{"name":"Most relevant","value":"relevance"},{"name":"newest","value":"newest"}]')
	assert text.contains('"name":"place","description":"A channel","required":false,"channel_types":[0,2]}')
	assert text.contains('"name":"topic","description":"A topic","required":false,"autocomplete":true}')
	assert text.contains('"name":"file","description":"A file","required":false,"file_types":["image",".pdf"]}')
}

fn test_options_fill_the_fields_from_the_interaction() {
	mut c, rec := recording_client()
	c.commands.add(Probe{})
	resolved := '{"users":{"7":{"id":"7","username":"ana"}},"members":{"7":{"nick":"Ani","roles":[]}},"roles":{"8":{"id":"8","name":"mods"}},"channels":{"9":{"id":"9","type":0,"name":"general"}},"attachments":{"11":{"id":"11","filename":"a.png","size":3,"url":"u","proxy_url":"p"}}}'
	options := '[{"name":"text","type":3,"value":"hi"},{"name":"limit","type":4,"value":3},{"name":"order","type":3,"value":"newest"},{"name":"exact","type":5,"value":true},{"name":"who","type":6,"value":"7"},{"name":"member","type":6,"value":"7"},{"name":"role","type":8,"value":"8"},{"name":"place","type":7,"value":"9"},{"name":"thing","type":9,"value":"8"},{"name":"file","type":11,"value":"11"},{"name":"big","type":4,"value":9007199254740991},{"name":"ratio","type":10,"value":0.5}]'
	c.handle_interaction(interaction(.application_command, '{"id":"1","name":"probe","type":1,"options":${options},"resolved":${resolved}}',
		'0'))
	assert rec.requests.len == 1
	assert rec.requests[0].url.ends_with('/interactions/10/tok/callback')
	assert reply(rec) == 'hi|3|newest|true|ana|Ani/ana|mods|general|mods|a.png|9007199254740991|0.5'
}

fn test_optional_options_stay_none() {
	mut c, rec := recording_client()
	c.commands.add(Probe{})
	c.handle_interaction(command('probe', '[{"name":"text","type":3,"value":"hi"},{"name":"exact","type":5,"value":false}]'))
	assert reply(rec) == 'hi|-1|relevance|false||/|||||0|0.0'
}

fn test_a_missing_required_option_goes_to_on_options_error() {
	mut c, rec := recording_client()
	c.commands.add(Probe{})
	c.handle_interaction(command('probe', '[]'))
	assert reply(rec) == 'Invalid options: the option `text` is missing.'
	assert ephemeral(rec)
	c.commands.defaults.on_options_error = fn (mut ctx CommandContext, failure IError) ! {
		ctx.write(content: 'custom: ${failure}')!
	}
	c.handle_interaction(command('probe', '[]'))
	assert reply(rec) == 'custom: the option `text` is missing'
}

fn test_autocomplete_answers_with_choices() {
	mut c, rec := recording_client()
	c.commands.add(Probe{})
	c.handle_interaction(interaction(.application_command_autocomplete, '{"id":"1","name":"probe","type":1,"options":[{"name":"text","type":3,"value":"x"},{"name":"topic","type":3,"value":"ga","focused":true}]}',
		'0'))
	assert rec.requests.len == 1
	assert rec.requests[0].body == '{"type":8,"data":{"choices":[{"name":"topic: ga","value":"ga"}]}}'
}

@[heap]
struct Log {
mut:
	lines []string
}

// Mark is a guard that writes its name, to show the order guards run in.
struct Mark {
mut:
	name string
	log  &Log = unsafe { nil }
}

fn (mut m Mark) check(mut _ CommandContext) ! {
	m.log.lines << m.name
}

@[Declare(name: 'ban', description: 'Ban someone')]
struct BanCmd {
mut:
	mark Mark
	who  discord.User @[Desc: 'Who']
}

fn (b BanCmd) run(mut ctx CommandContext) ! {
	ctx.write(content: 'ban ${b.who.username} at ${ctx.path}')!
}

@[Declare(name: 'kick', description: 'Kick someone')]
struct Kick {}

fn (k Kick) run(mut ctx CommandContext) ! {
	ctx.write(content: 'kick')!
}

@[Declare(name: 'mod', description: 'Moderation')]
struct Mod {
mut:
	mark Mark
	ban  BanCmd @[Sub]
	kick Kick   @[Sub]
}

@[Declare(name: 'lang', description: 'Language')]
struct Lang {}

fn (l Lang) run(mut ctx CommandContext) ! {
	ctx.write(content: 'lang')!
}

@[Contexts('guild')]
@[Declare(name: 'config', description: 'Server settings')]
@[Perms('manage_guild')]
struct Config {
mut:
	mark Mark
	mod  Mod  @[Sub]
	lang Lang @[Sub]
}

fn test_subcommands_form_a_tree_and_inherit_guards() {
	mut c, rec := recording_client()
	log := &Log{}
	c.commands.add(Config{
		mark: Mark{'config', log}
		mod:  Mod{
			mark: Mark{'mod', log}
			ban:  BanCmd{
				mark: Mark{'ban', log}
			}
		}
	})
	mut keys := c.commands.invokers.keys()
	keys.sort()
	assert keys == ['1:config lang', '1:config mod ban', '1:config mod kick']
	assert json2.encode(c.commands.entries[0].json) == '{"type":1,"name":"config","description":"Server settings","options":[{"type":2,"name":"mod","description":"Moderation","required":false,"options":[{"type":1,"name":"ban","description":"Ban someone","required":false,"options":[{"type":6,"name":"who","description":"Who","required":true}]},{"type":1,"name":"kick","description":"Kick someone","required":false,"options":[]}]},{"type":1,"name":"lang","description":"Language","required":false,"options":[]}],"default_member_permissions":"32","nsfw":false,"contexts":[0]}'
	c.handle_interaction(interaction(.application_command, '{"id":"1","name":"config","type":1,"options":[{"name":"mod","type":2,"options":[{"name":"ban","type":1,"options":[{"name":"who","type":6,"value":"7"}]}]}],"resolved":{"users":{"7":{"id":"7","username":"ana"}}}}',
		'0'))
	assert log.lines == ['config', 'mod', 'ban']
	assert reply(rec) == 'ban ana at config mod ban'
	c.handle_interaction(command('config', '[{"name":"lang","type":1,"options":[]}]'))
	assert log.lines == ['config', 'mod', 'ban', 'config']
	assert reply(rec) == 'lang'
}

struct Refuse {}

fn (mut r Refuse) check(mut _ CommandContext) ! {
	return deny('Not today.')
}

struct Halt {}

fn (mut h Halt) check(mut _ CommandContext) ! {
	return stop()
}

@[Declare(name: 'denied', description: 'Always denied')]
struct Denied {
mut:
	no Refuse
}

fn (d Denied) run(mut ctx CommandContext) ! {
	ctx.write(content: 'ran')!
}

@[Declare(name: 'halted', description: 'Always stopped')]
struct Halted {
mut:
	no Halt
}

fn (h Halted) run(mut ctx CommandContext) ! {
	ctx.write(content: 'ran')!
}

fn test_a_deny_answers_and_a_stop_is_silent() {
	mut c, rec := recording_client()
	c.commands.add(Denied{})
	c.commands.add(Halted{})
	c.handle_interaction(command('denied', '[]'))
	assert reply(rec) == 'Not today.'
	assert ephemeral(rec)
	c.handle_interaction(command('halted', '[]'))
	assert rec.requests.len == 1
}

@[Declare(name: 'slow', description: 'Once per minute')]
struct Slow {
mut:
	cd Cooldown = cooldown(1, time.minute)
}

fn (s Slow) run(mut ctx CommandContext) ! {
	ctx.write(content: 'left ${s.cd.remaining}')!
}

fn test_a_cooldown_limits_each_user_and_run_sees_its_state() {
	mut c, rec := recording_client()
	c.commands.add(Slow{})
	c.handle_interaction(command('slow', '[]'))
	assert reply(rec) == 'left 0'
	c.handle_interaction(command('slow', '[]'))
	assert reply(rec) == 'Slow down: try again in 60 s.'
}

@[Declare(name: 'slowkey', description: 'Translates its denials')]
struct SlowKey {
mut:
	cd Cooldown = cooldown(1, time.minute)
}

fn (s SlowKey) run(mut ctx CommandContext) ! {
	ctx.write(content: 'ran')!
}

fn (s SlowKey) on_guard_stop(mut ctx CommandContext, stop GuardStop) ! {
	ctx.write(content: '${stop.key} ${stop.args}')!
}

fn test_a_denial_has_a_key_and_args_to_translate() {
	mut c, rec := recording_client()
	c.commands.add(SlowKey{})
	c.commands.add(Slow{})
	c.handle_interaction(command('slowkey', '[]'))
	c.handle_interaction(command('slowkey', '[]'))
	assert reply(rec) == "cooldown {'seconds': '60'}"
	// The default on_guard_stop passes the reason to on_guard_error.
	c.handle_interaction(command('slow', '[]'))
	c.handle_interaction(command('slow', '[]'))
	assert reply(rec) == 'Slow down: try again in 60 s.'
	// A bot replaces it to translate every denial.
	c.commands.defaults.on_guard_stop = fn (mut ctx CommandContext, stop GuardStop) ! {
		if stop.key == 'cooldown' {
			ctx.write(content: 'Espera ${stop.args['seconds']} s.', ephemeral: true)!
		}
	}
	c.handle_interaction(command('slow', '[]'))
	assert reply(rec) == 'Espera 60 s.'
	assert ephemeral(rec)
	stopped := deny_key('staff_only', {}, '')
	assert stopped is GuardStop
	if stopped is GuardStop {
		assert stopped.reason == 'staff_only' && !stopped.silent()
	}
	assert (stop() as GuardStop).silent()
}

// CountingStore is a CooldownStore as a database would keep it: one count per key and window.
struct CountingStore {
mut:
	keys []string
}

fn (mut s CountingStore) hit(key string, uses int, per time.Duration) !CooldownHit {
	s.keys << key
	n := s.keys.filter(it == key).len
	if n > uses {
		return CooldownHit{
			retry_after: per / 2
		}
	}
	return CooldownHit{
		allowed:   true
		remaining: uses - n
	}
}

@[Declare(name: 'stored', description: 'Counted in a store')]
struct Stored {
mut:
	cd Cooldown
}

fn (s Stored) run(mut ctx CommandContext) ! {
	ctx.write(content: 'left ${s.cd.remaining}')!
}

fn test_a_cooldown_counts_in_the_store_it_is_given() {
	mut store := &CountingStore{}
	mut c, rec := recording_client()
	c.commands.add(Stored{
		cd: cooldown_in(store, '', 2, time.minute)
	})
	c.handle_interaction(command('stored', '[]'))
	assert reply(rec) == 'left 1'
	c.handle_interaction(command('stored', '[]'))
	assert reply(rec) == 'left 0'
	c.handle_interaction(command('stored', '[]'))
	assert reply(rec) == 'Slow down: try again in 30 s.'
	// The key is the command path, or the name given, and the user.
	assert store.keys == ['stored:7', 'stored:7', 'stored:7']

	// Two processes that share a store share the allowance.
	shared := memory_cooldown_store()
	mut a, rec_a := recording_client()
	mut b, rec_b := recording_client()
	a.commands.add(Stored{
		cd: cooldown_in(shared, 'deploy', 1, time.minute)
	})
	b.commands.add(Stored{
		cd: cooldown_in(shared, 'deploy', 1, time.minute)
	})
	a.handle_interaction(command('stored', '[]'))
	assert reply(rec_a) == 'left 0'
	b.handle_interaction(command('stored', '[]'))
	assert reply(rec_b) == 'Slow down: try again in 60 s.'
}

@[Declare(name: 'broken', description: 'Always fails')]
struct Broken {}

fn (b Broken) run(mut _ CommandContext) ! {
	return error('boom')
}

fn (b Broken) on_run_error(mut ctx CommandContext, failure IError) ! {
	ctx.write(content: 'hook: ${failure}')!
}

@[Declare(name: 'fails', description: 'Fails without a hook')]
struct Fails {}

fn (f Fails) run(mut _ CommandContext) ! {
	return error('boom')
}

fn test_run_errors_go_to_the_command_hook_or_the_default() {
	mut c, rec := recording_client()
	c.commands.add(Broken{})
	c.commands.add(Fails{})
	c.handle_interaction(command('broken', '[]'))
	assert reply(rec) == 'hook: boom'
	c.handle_interaction(command('fails', '[]'))
	assert reply(rec) == 'Something went wrong.'
	assert ephemeral(rec)
}

@[BotPerms('ban_members')]
@[Declare(name: 'banhammer', description: 'Needs to ban')]
struct Banhammer {}

fn (b Banhammer) run(mut ctx CommandContext) ! {
	ctx.write(content: 'banned')!
}

fn test_missing_bot_permissions_stop_the_command() {
	mut c, rec := recording_client()
	c.commands.add(Banhammer{})
	data := '{"id":"1","name":"banhammer","type":1}'
	c.handle_interaction(interaction(.application_command, data, '0'))
	assert reply(rec) == 'I need these permissions here: ban_members.'
	c.handle_interaction(interaction(.application_command, data, '4'))
	assert reply(rec) == 'banned'
	c.handle_interaction(interaction(.application_command, data, '8')) // administrator
	assert reply(rec) == 'banned'
}

// moderate_members is bit 40, past what V passes as `int` through a function type
// (vlang/v#32915).
@[BotPerms('moderate_members')]
@[Declare(name: 'silence', description: 'Needs to time out')]
struct Silence {}

fn (s Silence) run(mut ctx CommandContext) ! {
	ctx.write(content: 'silenced')!
}

fn test_the_default_permission_hooks_get_permissions_past_bit_31() {
	mut c, rec := recording_client()
	c.commands.add(Silence{})
	data := '{"id":"1","name":"silence","type":1}'
	c.handle_interaction(interaction(.application_command, data, '0'))
	assert reply(rec) == 'I need these permissions here: moderate_members.'
	c.commands.defaults.on_bot_permissions_fail = fn (mut ctx CommandContext, missing discord.Permissions) ! {
		ctx.write(content: '${u64(missing)}')!
	}
	c.handle_interaction(interaction(.application_command, data, '0'))
	assert reply(rec) == u64(discord.Permissions.moderate_members).str()
}

fn test_global_guards_run_before_every_command() {
	mut c, rec := recording_client()
	log := &Log{}
	c.commands.use(Mark{'global', log})
	c.commands.use(Refuse{})
	c.commands.add(Kick{})
	c.handle_interaction(command('kick', '[]'))
	assert log.lines == ['global']
	assert reply(rec) == 'Not today.'
}

@[UserMenu('User info')]
struct Info {}

fn (i Info) run(mut ctx CommandContext) ! {
	user := ctx.target_user() or { return error('no target') }
	ctx.write(content: 'info ${user.username}')!
}

fn test_a_user_menu_reads_its_target() {
	mut c, rec := recording_client()
	c.commands.add(Info{})
	assert json2.encode(c.commands.entries[0].json) == '{"type":2,"name":"User info","description":"","nsfw":false}'
	c.handle_interaction(interaction(.application_command, '{"id":"1","name":"User info","type":2,"target_id":"7","resolved":{"users":{"7":{"id":"7","username":"ana"}}}}',
		'0'))
	assert reply(rec) == 'info ana'
}

@[Declare(name: 'local', description: 'Only in one guild')]
@[Guilds('555')]
struct Local {}

fn (l Local) run(mut ctx CommandContext) ! {
	ctx.write(content: 'local')!
}

fn test_upload_puts_each_scope() ! {
	mut c, rec := recording_client()
	c.commands.add(Kick{})
	c.commands.add(Local{})
	c.upload_commands()!
	puts := rec.requests.filter(it.method == .put)
	assert puts.map(it.url) == ['${rest.api_base}/applications/42/commands',
		'${rest.api_base}/applications/42/guilds/555/commands']
	assert puts[0].body.contains('"name":"kick"') && !puts[0].body.contains('"name":"local"')
	assert puts[1].body.contains('"name":"local"') && !puts[1].body.contains('"name":"kick"')
	c.upload_commands(guild_id: discord.Snowflake{9})!
	last := rec.requests.last()
	assert last.url == '${rest.api_base}/applications/42/guilds/9/commands'
	assert last.body.contains('"name":"kick"') && last.body.contains('"name":"local"')
}

@[EntryPoint(name: 'launch', description: 'Opens the activity')]
struct Launch {}

fn test_the_entry_point_is_only_uploaded_globally() ! {
	mut c, rec := recording_client()
	c.commands.add(Kick{})
	c.commands.add(Launch{})
	c.upload_commands(guild_id: discord.Snowflake{9})!
	assert rec.requests.last().body.contains('"name":"kick"')
	assert !rec.requests.last().body.contains('"name":"launch"')
	c.upload_commands()!
	assert rec.requests.last().body.contains('"name":"launch"')
}

fn test_context_methods_use_the_interaction_webhook() ! {
	mut c, rec := recording_client()
	mut ctx := &CommandContext{
		interaction: json2.decode[discord.Interaction](command('x', '[]'))!
		client:      c
	}
	ctx.defer_reply(true)!
	assert rec.requests.last().body == '{"type":5,"data":{"flags":64}}'
	ctx.write(content: 'twice') or { assert err.msg().contains('already answered') }
	ctx.edit_response(content: 'done')!
	assert rec.requests.last().method == .patch
	assert rec.requests.last().url.ends_with('/webhooks/20/tok/messages/@original')
	ctx.followup(content: 'more')!
	assert rec.requests.last().url.ends_with('/webhooks/20/tok?wait=true')
	ctx.delete_response()!
	assert rec.requests.last().method == .delete
}

fn test_the_answered_state_is_public_and_reply_error_follows_it() ! {
	mut c, rec := recording_client()
	mut fresh := &CommandContext{
		interaction: json2.decode[discord.Interaction](command('x', '[]'))!
		client:      c
	}
	assert !fresh.replied() && !fresh.deferred()
	// Not answered yet: an ephemeral answer, whatever the options say.
	fresh.reply_error(
		content: 'Nope'
		embeds:  [discord.Embed{
			title: 'Error'
		}]
	)!
	assert rec.requests.last().body == '{"type":4,"data":{"content":"Nope","embeds":[{"title":"Error","fields":[]}],"flags":64}}'
	assert fresh.replied() && !fresh.deferred()
	// Answered: an ephemeral followup.
	fresh.reply_error(content: 'Again')!
	assert rec.requests.last().url.ends_with('/webhooks/20/tok?wait=true')
	assert rec.requests.last().body == '{"content":"Again","flags":64}'

	mut slow := &CommandContext{
		interaction: json2.decode[discord.Interaction](command('x', '[]'))!
		client:      c
	}
	slow.defer_reply(false)!
	assert slow.replied() && slow.deferred()
	// Deferred: it fills in the loading answer.
	slow.reply_error(content: 'Late')!
	assert rec.requests.last().method == .patch
	assert rec.requests.last().url.ends_with('/webhooks/20/tok/messages/@original')
	assert rec.requests.last().body == '{"content":"Late"}'
}

@[Declare(name: 'slowfail', description: 'Defers, then fails')]
struct SlowFail {}

fn (f SlowFail) run(mut ctx CommandContext) ! {
	ctx.defer_reply(false)!
	return error('boom')
}

fn test_a_replaced_default_hook_sees_the_answered_state() {
	mut c, rec := recording_client()
	c.commands.add(SlowFail{})
	c.commands.add(Fails{})
	c.commands.defaults.on_run_error = fn (mut ctx CommandContext, failure IError) ! {
		state := if ctx.deferred() {
			'deferred'
		} else if ctx.replied() {
			'replied'
		} else {
			'new'
		}
		ctx.reply_error(content: 'Falló (${state})')!
	}
	c.handle_interaction(command('slowfail', '[]'))
	assert rec.requests.last().method == .patch
	assert rec.requests.last().body == '{"content":"Falló (deferred)"}'
	c.handle_interaction(command('fails', '[]'))
	assert reply(rec) == 'Falló (new)'
	assert ephemeral(rec)
}
