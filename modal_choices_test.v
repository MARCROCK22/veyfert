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
		status: 204
	}
}

fn recording_client() (&Client, &Recorder) {
	mut c := new_client(token: 'test')
	rec := &Recorder{}
	c.rest.transport = rec
	return c, rec
}

fn last_body(rec &Recorder) string {
	return if rec.requests.len > 0 { rec.requests.last().body } else { '' }
}

fn wait_collectors(mut c Client, wanted int) {
	for _ in 0 .. 400 {
		c.mu.lock()
		n := c.collectors['INTERACTION_CREATE'].len
		c.mu.unlock()
		if n >= wanted {
			return
		}
		time.sleep(5 * time.millisecond)
	}
	panic('fewer than ${wanted} collectors registered')
}

@[Modal(custom_id: 'equip', title: 'Equip')]
struct Equip {
mut:
	character string   @[Label: 'Character'; Placeholder: 'Who'; Select; TextDisplay: 'Pick **one**.']
	backup    ?string  @[Label: 'Backup'; Radio]
	items     []string @[Checkboxes; Label: 'Items'; Max: 3]
	note      ?string  @[Label: 'Note']
}

fn (e Equip) submit(mut ctx ModalContext) ! {
	ctx.write(content: '${e.character}|${e.backup or { '-' }}|${e.items}|${e.note or { '-' }}')!
}

@[Modal(custom_id: 'tags', title: 'Tags')]
struct Tagged {
mut:
	tags  []string  @[Label: 'Tags'; Max: 9; Min: 2]
	other ?[]string @[Label: 'Other']
}

fn (t Tagged) submit(mut ctx ModalContext) ! {
	ctx.write(content: '${t.tags}|${t.other or { ['none'] }}')!
}

fn options(names ...string) []discord.SelectOption {
	return names.map(discord.SelectOption{
		label: it.to_upper()
		value: it
	})
}

fn slash_context(c &Client) &InteractionContext {
	return &InteractionContext{
		interaction: json2.decode[discord.Interaction](interaction_json(.application_command, '{"id":"1","name":"x","type":1}')) or {
			panic(err)
		}
		client:      c
	}
}

fn interaction_json(kind discord.InteractionType, data string) string {
	return '{"id":"10","application_id":"20","type":${int(kind)},"token":"tok","channel_id":"40","user":{"id":"7","username":"ana"},"data":${data}}'
}

fn test_choices_and_texts_are_given_when_the_modal_opens() ! {
	mut c, rec := recording_client()
	mut ctx := slash_context(c)
	ctx.modal(Equip{
		character: 'bo'
	},
		choices: {
			'character': options('al', 'bo')
			'backup':    options('al', 'bo')
			'items':     options('axe', 'bow')
		}
		texts:   {
			'character': 'You have **2**.'
		}
	)!
	assert last_body(rec) == '{"type":9,"data":{"custom_id":"equip","title":"Equip","components":[{"type":10,"content":"You have **2**."},{"type":18,"label":"Character","component":{"type":3,"custom_id":"character","placeholder":"Who","required":true,"options":[{"label":"AL","value":"al"},{"label":"BO","value":"bo","default":true}]}},{"type":18,"label":"Backup","component":{"type":21,"custom_id":"backup","required":false,"options":[{"label":"AL","value":"al"},{"label":"BO","value":"bo"}]}},{"type":18,"label":"Items","component":{"type":22,"custom_id":"items","max_values":2,"required":true,"options":[{"label":"AXE","value":"axe"},{"label":"BOW","value":"bow"}]}},{"type":18,"label":"Note","component":{"type":4,"custom_id":"note","style":1,"required":false}}]}}'
}

fn test_a_list_of_strings_is_a_select_of_several() ! {
	mut c, rec := recording_client()
	mut ctx := slash_context(c)
	ctx.modal(Tagged{
		tags: ['b']
	},
		custom_id: 'tags:9'
		choices:   {
			'tags':  options('a', 'b', 'c')
			'other': options('d')
		}
		texts:     {
			'other': 'Or **not**.'
		}
	)!
	assert last_body(rec) == '{"type":9,"data":{"custom_id":"tags:9","title":"Tags","components":[{"type":18,"label":"Tags","component":{"type":3,"custom_id":"tags","min_values":2,"max_values":3,"required":true,"options":[{"label":"A","value":"a"},{"label":"B","value":"b","default":true},{"label":"C","value":"c"}]}},{"type":10,"content":"Or **not**."},{"type":18,"label":"Other","component":{"type":3,"custom_id":"other","max_values":1,"required":false,"options":[{"label":"D","value":"d"}]}}]}}'
}

fn open_error(choices map[string][]discord.SelectOption, texts map[string]string) string {
	mut c, rec := recording_client()
	mut ctx := slash_context(c)
	ctx.modal(Equip{}, choices: choices, texts: texts) or {
		assert rec.requests.len == 0 && !ctx.replied // it can still be answered
		return err.msg()
	}
	return ''
}

fn test_wrong_choices_are_an_error_and_not_a_panic() {
	good := {
		'character': options('al')
		'backup':    options('al', 'bo')
		'items':     options('axe')
	}
	assert open_error({}, {}).contains('`character` has 0 choices; a select takes 1 to 25')
	mut lonely := good.clone()
	lonely['backup'] = options('al')
	assert open_error(lonely, {}).contains('`backup` has 1 choices; a radio group takes 2 to 10')
	mut typo := good.clone()
	typo['charcter'] = options('al')
	assert open_error(typo, {}).contains('`charcter`')
	mut fixed := good.clone()
	fixed['note'] = options('al')
	assert open_error(fixed, {}).contains('`note`') // a text input has no choices
	assert open_error(good, {
		'nothing': 'x'
	}).contains('`nothing`')
	// Texts count for Discord's limit of 5.
	assert open_error(good, {
		'items': 'x'
		'note':  'y'
	}).contains('7 components')
}

fn test_the_picked_values_fill_the_texts() {
	mut c, rec := recording_client()
	c.modals.add(Equip{}) // its choices are not known yet, and that is fine
	c.modals.add(Tagged{})
	c.handle_interaction(interaction_json(.modal_submit, '{"custom_id":"equip","components":[{"type":10,"id":1},{"type":18,"component":{"type":3,"custom_id":"character","values":["bo"]}},{"type":18,"component":{"type":21,"custom_id":"backup","value":null}},{"type":18,"component":{"type":22,"custom_id":"items","values":["axe","bow"]}},{"type":18,"component":{"type":4,"custom_id":"note","value":""}}]}'))
	assert answer(rec) == "bo|-|['axe', 'bow']|-"
	c.handle_interaction(interaction_json(.modal_submit, '{"custom_id":"tags","components":[{"type":18,"component":{"type":3,"custom_id":"tags","values":["a","c"]}},{"type":18,"component":{"type":3,"custom_id":"other","values":[]}}]}'))
	assert answer(rec) == "['a', 'c']|['none']"
}

fn answer(rec &Recorder) string {
	return last_body(rec).all_after('"content":"').all_before('"}}').replace('\\"', '"')
}

// Order handles a modal built by hand: it has no inputs of its own.
@[CustomId('order')]
@[CustomIdRegex('^order:')]
struct Order {}

fn (o Order) submit(mut ctx ModalContext) ! {
	who := ctx.read[discord.User]('who')!
	colors := ctx.read[discord.Color]('color')!
	sizes := ctx.read[OrderSize]('size')!
	ctx.write(
		content: '${ctx.custom_id}|${ctx.value('count') or { 'none' }}|${ctx.value('note') or { 'none' }}|${ctx.read[string]('extras')!}|${who.map(it.username)}|${ctx.read[bool]('gift')!}|${colors}|${sizes}|${ctx.value('absent') or { 'none' }}'
	)!
}

enum OrderSize {
	small
	large
}

fn test_a_modal_built_by_hand_is_opened_and_read() ! {
	mut c, rec := recording_client()
	mut ctx := slash_context(c)
	ctx.open_modal(
		custom_id:  'order'
		title:      'Order'
		components: [
			discord.text_display('**3** left'),
			discord.label('How many?', discord.text_input(custom_id: 'count', style: .short), none),
		]
	)!
	assert last_body(rec) == '{"type":9,"data":{"custom_id":"order","title":"Order","components":[{"type":10,"content":"**3** left"},{"type":18,"label":"How many?","component":{"type":4,"custom_id":"count","style":1}}]}}'
	ctx.open_modal(custom_id: 'order', title: 'Order') or { assert err.msg().contains('first answer') }
	mut empty := slash_context(c)
	empty.open_modal(custom_id: 'order', title: 'Order') or { assert err.msg().contains('0 components') }
	assert !empty.replied

	c.modals.add(Order{})
	sent := '"components":[{"type":10,"id":1},{"type":18,"component":{"type":4,"custom_id":"count","value":"2"}},{"type":18,"component":{"type":4,"custom_id":"note","value":""}},{"type":18,"component":{"type":22,"custom_id":"extras","values":["a","b"]}},{"type":18,"component":{"type":5,"custom_id":"who","values":["8"]}},{"type":18,"component":{"type":23,"custom_id":"gift","value":true}},{"type":18,"component":{"type":28,"custom_id":"color","value":255}},{"type":18,"component":{"type":21,"custom_id":"size","value":"large"}}],"resolved":{"users":{"8":{"id":"8","username":"bob"}}}'
	c.handle_interaction(interaction_json(.modal_submit, '{"custom_id":"order",${sent}}'))
	assert answer(rec) == "order|2|none|['a', 'b']|['bob']|[true]|[#0000ff]|[large]|none"
	c.handle_interaction(interaction_json(.modal_submit, '{"custom_id":"order:5",${sent}}'))
	assert answer(rec).starts_with('order:5|2|')
}

fn test_a_submission_is_awaited_with_its_choices() ! {
	mut c, _ := recording_client()
	mut ctx := slash_context(c)
	got := chan string{cap: 1}
	spawn fn (mut ctx InteractionContext, got chan string) {
		form, sent := ctx.wait_for_modal(Tagged{}, 5 * time.second,
			custom_id: 'tags:1'
			choices:   {
				'tags':  options('a', 'b')
				'other': options('d')
			}
		) or {
			got <- 'none'
			return
		}
		got <- '${form.tags} ${sent.custom_id}'
	}(mut ctx, got)
	wait_collectors(mut c, 1)
	sent := '"components":[{"type":18,"component":{"type":3,"custom_id":"tags","values":["b","a"]}}]}'
	c.dispatch(0, 'INTERACTION_CREATE', interaction_json(.modal_submit, '{"custom_id":"tags",${sent}'))
	c.dispatch(0, 'INTERACTION_CREATE', interaction_json(.modal_submit, '{"custom_id":"tags:1",${sent}'))
	assert <-got == "['b', 'a'] tags:1"
	// A modal that does not open is not waited for.
	mut closed := slash_context(c)
	started := time.now()
	closed.wait_for_modal(Tagged{}, time.minute) or {
		assert time.since(started) < 30 * time.second
		return
	}
	assert false, 'the modal opened without choices'
}

fn test_the_submission_of_a_modal_built_by_hand_is_awaited() ! {
	mut c, _ := recording_client()
	mut ctx := slash_context(c)
	ctx.open_modal(
		custom_id:  'ask'
		title:      'Ask'
		components: [
			discord.label('Name', discord.text_input(custom_id: 'name', style: .short), none),
		]
	)!
	got := chan string{cap: 1}
	spawn fn (mut ctx InteractionContext, got chan string) {
		sent := ctx.wait_for_submission('ask', 5 * time.second) or {
			got <- 'timeout'
			return
		}
		got <- sent.value('name') or { 'empty' }
	}(mut ctx, got)
	wait_collectors(mut c, 1)
	c.dispatch(0, 'INTERACTION_CREATE', interaction_json(.modal_submit, '{"custom_id":"ask","components":[{"type":18,"component":{"type":4,"custom_id":"name","value":"Ana"}}]}'))
	assert <-got == 'Ana'
	assert ctx.wait_for_submission('never', time.millisecond) == none
}

// Discord does not tell when a user closes a modal, so the wait of the first one goes on when they
// open it again.
fn test_only_the_last_wait_takes_a_submission() {
	mut c, _ := recording_client()
	mut ctx := slash_context(c)
	seen := chan string{cap: 4}
	c.on_raw(fn [seen] (e RawEvent, mut _ Client) ! {
		seen <- e.name
	})
	got := chan string{cap: 2}
	for i, name in ['first', 'second'] {
		// The first has to give up by itself; the second gets its answer long before.
		timeout := if i == 0 { 2 * time.second } else { 30 * time.second }
		spawn fn [name, got, timeout] (mut ctx InteractionContext) {
			ctx.wait_for_submission('ask', timeout) or {
				got <- '${name}: none'
				return
			}
			got <- '${name}: sent'
		}(mut ctx)
		wait_collectors(mut c, i + 1)
	}
	c.dispatch(0, 'INTERACTION_CREATE', interaction_json(.modal_submit, '{"custom_id":"ask","components":[]}'))
	mut results := [<-got, <-got]
	results.sort()
	assert results == ['first: none', 'second: sent']
	// The handlers do not get it, and the raw listeners do.
	assert c.interaction_jobs.len == 0 && c.jobs.len == 1
	c.run_job(<-c.jobs)
	event := <-seen
	assert event == 'INTERACTION_CREATE'
}
