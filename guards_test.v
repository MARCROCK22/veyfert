module veyfert

import json2
import time
import veyfert.discord
import veyfert.rest

@[heap]
struct Recorder {
mut:
	requests []rest.HttpRequest
}

fn (mut r Recorder) send(req rest.HttpRequest) !rest.HttpResponse {
	r.requests << req
	return rest.HttpResponse{
		status: 200
		body:   '{"id":"900","channel_id":"40","author":{"id":"1","username":"bot"},"content":"","timestamp":""}'
	}
}

fn recording_client() (&Client, &Recorder) {
	mut c := new_client(token: 'test', prefixes: ['!'])
	rec := &Recorder{}
	c.rest.transport = rec
	return c, rec
}

// interaction comes from a member without permissions; `app_permissions` are the bot's.
fn interaction(kind discord.InteractionType, app_permissions string, data string) string {
	return '{"id":"10","application_id":"20","type":${int(kind)},"token":"tok","app_permissions":"${app_permissions}","guild_id":"30","channel_id":"40","member":{"user":{"id":"7","username":"ana"},"roles":[],"permissions":"0"},"message":{"id":"55","channel_id":"40","content":""},"data":${data}}'
}

fn answer(rec &Recorder) string {
	if rec.requests.len == 0 {
		return '(nothing)'
	}
	body := rec.requests.last().body
	sent := json2.decode[Callback[MessagePayload]](body) or { return body }
	return sent.data.content or { body }
}

@[heap]
struct Log {
mut:
	steps []string
}

fn (mut l Log) add(step string) {
	l.steps << step
}

// Step notes that it ran, at the stage it is given; `stops` makes it deny.
struct Step {
	name  string
	when  GuardStage
	stops bool
	log   &Log = unsafe { nil }
mut:
	seen string // for `run`
}

fn (s Step) stage() GuardStage {
	return s.when
}

fn (mut s Step) note() ! {
	mut l := s.log
	l.add(s.name)
	if s.stops {
		return deny('stopped at ${s.name}')
	}
	s.seen = s.name
}

fn (mut s Step) check(mut _ CommandContext) ! {
	s.note()!
}

fn (mut s Step) check_handler(mut _ InteractionContext) ! {
	s.note()!
}

// Plain has no stage.
struct Plain {
	log &Log = unsafe { nil }
}

fn (mut p Plain) check(mut _ CommandContext) ! {
	mut l := p.log
	l.add('plain')
}

// Staged declares its guards from the last stage to the first.
@[BotPerms('manage_messages')]
@[Declare(name: 'staged', description: 'Has a guard of each stage')]
struct Staged {
	log &Log
mut:
	plain Plain
	late  Step
	mid   Step
	early Step
	n     int @[Desc: 'A number'; Max: 9]
}

fn (s Staged) on_before_options(mut _ CommandContext) ! {
	mut l := s.log
	l.add('on_before_options')
}

fn (s Staged) check_options(mut _ CommandContext) ! {
	mut l := s.log
	l.add('options ${s.n}')
}

fn (s Staged) on_before_guards(mut _ CommandContext) ! {
	mut l := s.log
	l.add('on_before_guards')
}

fn (s Staged) run(mut ctx CommandContext) ! {
	mut l := s.log
	l.add('run')
	ctx.write(content: '${s.early.seen} ${s.mid.seen} ${s.late.seen}')!
}

@[Declare(name: 'group', description: 'Has a guard for its subcommands')]
struct Group {
	early Step
	late  Step
	sub   Staged @[Sub]
}

fn staged(log &Log, stops string) Staged {
	return Staged{
		log:   log
		plain: Plain{log}
		late:  Step{'late', .after_options, stops == 'late', log, ''}
		mid:   Step{'mid', .before_options, stops == 'mid', log, ''}
		early: Step{'early', .before_permissions, stops == 'early', log, ''}
	}
}

const n_is_3 = '[{"name":"n","type":4,"value":3}]'

fn run_staged(stops string, app_permissions string, options string) ([]string, string) {
	mut c, rec := recording_client()
	mut log := &Log{}
	c.commands.add(staged(log, stops))
	c.handle_interaction(interaction(.application_command, app_permissions,
		'{"id":"1","name":"staged","type":1,"options":${options}}'))
	return log.steps, answer(rec)
}

fn test_guards_run_at_their_stage_and_keep_their_state() {
	steps, said := run_staged('', '8', n_is_3)
	assert steps == ['early', 'mid', 'on_before_options', 'options 3', 'on_before_guards', 'plain',
		'late', 'run']
	assert said == 'early mid late'
}

fn test_a_guard_that_stops_keeps_the_later_stages_from_running() {
	// The bot lacks the permission in all of them: only the first guard is ahead of that check.
	steps, said := run_staged('early', '0', n_is_3)
	assert steps == ['early'] && said == 'stopped at early'
	lacking, refused := run_staged('mid', '0', n_is_3)
	assert lacking == ['early'] && refused == 'I need these permissions here: manage_messages.'
	mid, denied := run_staged('mid', '8', n_is_3)
	assert mid == ['early', 'mid'] && denied == 'stopped at mid'
	// A missing option stops it between the second stage and the last.
	wrong, invalid := run_staged('late', '8', '[]')
	assert wrong == ['early', 'mid', 'on_before_options'] && invalid.starts_with('Invalid options')
}

fn test_global_and_group_guards_go_first_within_a_stage() {
	mut c, _ := recording_client()
	mut log := &Log{}
	c.commands.use(Step{'global late', .after_options, false, log, ''})
	c.commands.use(Step{'global early', .before_permissions, false, log, ''})
	c.commands.add(Group{
		early: Step{'group early', .before_permissions, false, log, ''}
		late:  Step{'group late', .after_options, false, log, ''}
		sub:   staged(log, '')
	})
	c.handle_interaction(interaction(.application_command, '8', '{"id":"1","name":"group","type":1,"options":[{"name":"staged","type":1,"options":[{"name":"n","type":4,"value":1}]}]}'))
	assert log.steps == ['global early', 'group early', 'early', 'mid', 'on_before_options', 'options 1',
		'on_before_guards', 'global late', 'group late', 'plain', 'late', 'run']
}

@[Declare(name: 'built', description: 'Moves the built-in guards')]
struct Built {
mut:
	cd    Cooldown           = cooldown(1, time.minute).at(.before_options)
	perms RequirePermissions = require_permissions(.kick_members)
	n     int @[Desc: 'A number']
}

fn (b Built) run(mut ctx CommandContext) ! {
	ctx.write(content: 'ran')!
}

fn test_the_built_in_guards_move_with_at() {
	mut c, rec := recording_client()
	c.commands.add(Built{})
	call := fn [mut c] (options string) {
		c.handle_interaction(interaction(.application_command, '8', '{"id":"1","name":"built","type":1,"options":${options}}'))
	}
	// The cooldown counts the use though the option is missing, and denies the next one.
	call('[]')
	assert answer(rec).starts_with('Invalid options')
	call(n_is_3)
	assert answer(rec).starts_with('Slow down')

	assert cooldown(1, time.minute).stage() == .after_options
	moved := require_permissions(.kick_members).at(.before_permissions)
	assert moved.stage() == .before_permissions && moved.perms == .kick_members
}

@[CustomId('press')]
struct Press {
	log &Log
mut:
	late  Step
	mid   Step
	early Step
}

fn (p Press) on_before_guards(mut _ ComponentContext) ! {
	mut l := p.log
	l.add('on_before_guards')
}

fn (p Press) run(mut ctx ComponentContext) ! {
	ctx.update(content: '${p.early.seen} ${p.mid.seen} ${p.late.seen}')!
}

@[Modal(custom_id: 'form', title: 'Form')]
struct Form {
mut:
	late Step
	mid  Step
	who  discord.User @[Label: 'Who']
}

fn (f Form) submit(mut ctx ModalContext) ! {
	ctx.write(content: '${f.mid.seen} ${f.late.seen} ${f.who.username}')!
}

fn test_components_and_modals_run_their_guards_by_stage() {
	mut c, rec := recording_client()
	mut log := &Log{}
	c.components.use(Step{'global late', .after_options, false, log, ''})
	c.components.add(Press{
		log:   log
		late:  Step{'late', .after_options, false, log, ''}
		mid:   Step{'mid', .before_options, false, log, ''}
		early: Step{'early', .before_permissions, false, log, ''}
	})
	c.handle_interaction(interaction(.message_component, '8', '{"custom_id":"press","component_type":2}'))
	assert log.steps == ['early', 'mid', 'on_before_guards', 'global late', 'late']
	assert answer(rec) == 'early mid late'

	// A modal's fields are its options: they are read between the last two stages.
	for stops in [true, false] {
		mut m, mrec := recording_client()
		m.modals.add(Form{
			late: Step{'late', .after_options, false, log, ''}
			mid:  Step{'mid', .before_options, stops, log, ''}
		})
		m.handle_interaction(interaction(.modal_submit, '8', '{"custom_id":"form","components":[]}'))
		assert answer(mrec) == if stops {
			'stopped at mid'
		} else {
			'Invalid form: `who` is missing.'
		}
	}
}
