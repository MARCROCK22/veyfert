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
		body:   '{"id":"99","channel_id":"40","author":{"id":"1","username":"bot"},"content":"","timestamp":""}'
	}
}

fn recording_client() (&Client, &Recorder) {
	mut c := new_client(token: 'test')
	rec := &Recorder{}
	c.rest.transport = rec
	return c, rec
}

fn interaction(kind discord.InteractionType, data string) string {
	return '{"id":"10","application_id":"20","type":${int(kind)},"token":"tok","guild_id":"30","channel_id":"40","member":{"user":{"id":"7","username":"ana"},"roles":[]},"message":{"id":"55","channel_id":"40","author":{"id":"1","username":"bot"},"content":"","timestamp":""},"data":${data}}'
}

fn last_body(rec &Recorder) string {
	return if rec.requests.len > 0 { rec.requests.last().body } else { '' }
}

fn test_v1_components_match_discords_json() {
	row := discord.action_row(discord.button(style: .primary, label: 'Yes', custom_id: 'yes'), discord.button(
		label: 'Docs'
		url:   'https://discord.com'
	), discord.button(
		label:     'No'
		custom_id: 'no'
		disabled:  true
		emoji:     discord.Emoji{
			name: '🛑'
		}
	))
	assert json2.encode(row) == '{"type":1,"components":[{"type":2,"custom_id":"yes","style":1,"label":"Yes"},{"type":2,"style":5,"label":"Docs","url":"https://discord.com"},{"type":2,"custom_id":"no","style":2,"label":"No","emoji":{"name":"🛑"},"disabled":true}]}'
	pick := discord.string_select(
		custom_id:   'class'
		placeholder: 'Choose a class'
		max_values:  2
		options:     [discord.SelectOption{
			label: 'Rogue'
			value: 'rogue'
		}, discord.SelectOption{
			label:       'Mage'
			value:       'mage'
			description: 'Turns things into frogs'
		}]
	)
	assert json2.encode(pick) == '{"type":3,"custom_id":"class","placeholder":"Choose a class","max_values":2,"options":[{"label":"Rogue","value":"rogue"},{"label":"Mage","value":"mage","description":"Turns things into frogs"}]}'
	assert json2.encode(discord.channel_select(custom_id: 'where', channel_types: [.guild_text])) == '{"type":8,"custom_id":"where","channel_types":[0]}'
}

fn test_v2_components_nest_their_single_children_as_objects() {
	card := discord.container([
		discord.section(['**Veyfert**', 'A V library'], discord.thumbnail('https://x.dev/a.png',
			description: 'logo'
		)),
		discord.separator(spacing: .large),
		discord.media_gallery(discord.MediaItem{
			media: discord.Media{
				url: 'https://x.dev/b.png'
			}
		}),
		discord.file_component('attachment://notes.txt'),
		discord.action_row(discord.button(label: 'Ok', custom_id: 'ok')),
	], accent_color: 0x5865F2)
	assert json2.encode(card) == '{"type":17,"accent_color":5793266,"components":[{"type":9,"components":[{"type":10,"content":"**Veyfert**"},{"type":10,"content":"A V library"}],"accessory":{"type":11,"media":{"url":"https://x.dev/a.png"},"description":"logo"}},{"type":14,"divider":true,"spacing":2},{"type":12,"items":[{"media":{"url":"https://x.dev/b.png"}}]},{"type":13,"file":{"url":"attachment://notes.txt"}},{"type":1,"components":[{"type":2,"custom_id":"ok","style":2,"label":"Ok"}]}]}'
	input := discord.label('Your name', discord.text_input(custom_id: 'name', max_length: 32), 'As shown')
	assert json2.encode(input) == '{"type":18,"label":"Your name","description":"As shown","component":{"type":4,"custom_id":"name","style":1,"max_length":32}}'
}

fn test_collapsibles_and_overflow_menus_are_written_as_discord_reads_them() {
	notes := discord.collapsible(discord.CollapsibleItem{
		label:      'New'
		expanded:   true
		components: [discord.text_display('Bort')]
	}, discord.CollapsibleItem{
		label:       'Fixes'
		description: 'Four'
		components:  [discord.text_display('Cows')]
	})
	assert json2.encode(notes) == '{"type":24,"items":[{"label":"New","expanded":true,"components":[{"type":10,"content":"Bort"}]},{"label":"Fixes","description":"Four","expanded":false,"components":[{"type":10,"content":"Cows"}]}]}'
	more := discord.overflow_menu(discord.MenuGroup{
		label: 'More'
		items: [
			discord.menu_item(label: 'Kick', custom_id: 'kick'),
			discord.menu_item(
				label:       'Ban'
				custom_id:   'ban'
				style:       .danger
				description: 'For good'
				disabled:    true
			),
		]
	}, discord.MenuGroup{
		items: [discord.menu_item(label: 'History', url: 'https://x.dev')]
	})
	assert json2.encode(more) == '{"type":25,"groups":[{"label":"More","components":[{"type":26,"custom_id":"kick","style":1,"label":"Kick"},{"type":26,"custom_id":"ban","style":2,"label":"Ban","disabled":true,"description":"For good"}]},{"components":[{"type":26,"style":3,"label":"History","url":"https://x.dev"}]}]}'
	assert json2.encode(discord.section(['x'], more)).contains('"accessory":{"type":25,"groups":[')
	assert json2.encode(discord.thumbnail('https://x.dev/a.png', size: .small)) == '{"type":11,"media":{"url":"https://x.dev/a.png"},"size":4}'
	assert json2.encode(discord.color_picker('accent', default: 0x5865F2, required: false)) == '{"type":28,"custom_id":"accent","required":false,"default":5793266}'
	assert json2.encode(discord.checkbox('ok', true)) == '{"type":23,"custom_id":"ok","default":true}'
}

fn test_an_overflow_menu_in_a_row_needs_components_v2() ! {
	more := discord.overflow_menu(discord.MenuGroup{
		items: [discord.menu_item(label: 'Kick', custom_id: 'kick')]
	})
	payload := message_payload(
		components: [discord.action_row(discord.button(label: 'a', custom_id: 'a'), more)]
	)!
	assert (payload.flags or { discord.MessageFlags.crossposted }) == .components_v2
}

fn test_the_payload_sets_flags_and_validates_embeds() ! {
	v2 := message_payload(components: [discord.text_display('hi')], ephemeral: true)!
	assert (v2.flags or { discord.MessageFlags.crossposted }) == discord.MessageFlags.components_v2 | .ephemeral
	v1 := message_payload(
		components: [discord.action_row(discord.button(label: 'a', custom_id: 'a'))]
	)!
	assert v1.flags == none
	with_poll := message_payload(
		poll: discord.poll('Tabs or spaces?', ['Tabs', 'Spaces'], 24, false)
	)!
	assert json2.encode(with_poll) == '{"poll":{"question":{"text":"Tabs or spaces?"},"answers":[{"poll_media":{"text":"Tabs"}},{"poll_media":{"text":"Spaces"}}],"allow_multiselect":false,"duration":24}}'
	mut failed := ''
	message_payload(
		embeds: [discord.Embed{
			title: 'x'.repeat(257)
		}]
	) or { failed = err.msg() }
	assert failed.contains('title has 257 characters')
	failed = ''
	discord.Embed{
		fields: []discord.EmbedField{len: 26, init: discord.EmbedField{'a', 'b', false}}
	}.validate() or { failed = err.msg() }
	assert failed.contains('26 fields')
	failed = ''
	discord.Embed{
		fields: []discord.EmbedField{len: 7, init: discord.EmbedField{'n', 'v'.repeat(1000), false}}
	}.validate() or { failed = err.msg() }
	assert failed.contains('6000')
}

@[CustomId('confirm')]
struct Confirm {}

fn (h Confirm) run(mut ctx ComponentContext) ! {
	ctx.update(content: 'confirmed', components: [])!
}

@[CustomIdPrefix('vote:')]
struct Vote {}

fn (h Vote) run(mut ctx ComponentContext) ! {
	ctx.write(content: 'vote ${ctx.custom_id.all_after(':')} ${ctx.values}', ephemeral: true)!
}

@[CustomIdPrefix('vote:extra:')]
struct VoteExtra {}

fn (h VoteExtra) run(mut ctx ComponentContext) ! {
	ctx.defer_update()!
}

fn test_components_route_by_exact_id_then_longest_prefix() {
	mut c, rec := recording_client()
	c.components.add(Vote{})
	c.components.add(VoteExtra{})
	c.components.add(Confirm{})
	c.handle_interaction(interaction(.message_component, '{"custom_id":"confirm","component_type":2}'))
	assert last_body(rec) == '{"type":7,"data":{"content":"confirmed","components":[]}}'
	c.handle_interaction(interaction(.message_component, '{"custom_id":"vote:3","component_type":3,"values":["a","b"]}'))
	assert last_body(rec) == '{"type":4,"data":{"content":"vote 3 [\'a\', \'b\']","flags":64}}'
	c.handle_interaction(interaction(.message_component, '{"custom_id":"vote:extra:1","component_type":2}'))
	assert last_body(rec) == '{"type":6,"data":{}}'
	assert rec.requests.len == 3
	c.handle_interaction(interaction(.message_component, '{"custom_id":"unknown","component_type":2}'))
	assert rec.requests.len == 3
}

fn test_an_edit_lists_the_attachments_it_keeps() ! {
	card := discord.File{
		name:        'card.png'
		data:        [u8(1)]
		description: 'Page 2'
	}
	// Without `attachments` and descriptions the field is left out: Discord keeps the old
	// attachments and adds the files.
	assert json2.encode(message_payload(files: [discord.File{ name: 'a.txt' }])!) == '{}'
	// `[]` keeps none of the old ones, so the files replace them.
	assert json2.encode(message_payload(files: [card], attachments: [])!) == '{"attachments":[{"id":"0","filename":"card.png","description":"Page 2"}]}'
	// Kept attachments come first, by ID; the new files follow by index.
	assert json2.encode(message_payload(
		files:       [discord.File{ name: 'b.txt' }, card]
		attachments: [discord.AttachmentRef{
			id: discord.Snowflake{
				value: 77
			}
		}, discord.AttachmentRef{
			id:          discord.Snowflake{
				value: 78
			}
			description: 'Old'
		}]
	)!) == '{"attachments":[{"id":"77"},{"id":"78","description":"Old"},{"id":"0","filename":"b.txt"},{"id":"1","filename":"card.png","description":"Page 2"}]}'
	// A spoiler is told in the list too, and can be taken away from a kept attachment.
	assert json2.encode(message_payload(
		files:       [discord.File{ name: 'end.png', is_spoiler: true }]
		attachments: [discord.AttachmentRef{
			id:         discord.Snowflake{
				value: 77
			}
			is_spoiler: false
		}]
	)!) == '{"attachments":[{"id":"77","is_spoiler":false},{"id":"0","filename":"end.png","is_spoiler":true}]}'
	assert json2.encode(message_payload(files: [discord.File{ name: 'a.png', is_spoiler: true }])!) == '{"attachments":[{"id":"0","filename":"a.png","is_spoiler":true}]}'
	// Removing every attachment needs no files.
	assert json2.encode(message_payload(attachments: [])!) == '{"attachments":[]}'

	mut c, rec := recording_client()
	mut ctx := &InteractionContext{
		interaction: json2.decode[discord.Interaction](interaction(.message_component, '{"custom_id":"page","component_type":2}'))!
		client:      c
	}
	ctx.update(files: [card], attachments: [])!
	assert rec.requests.last().body.contains('{"type":7,"data":{"attachments":[{"id":"0","filename":"card.png","description":"Page 2"}]}}')
	assert rec.requests.last().body.contains('name="files[0]"; filename="card.png"')
	ctx.edit_response(files: [card], attachments: [])!
	assert rec.requests.last().url.ends_with('/webhooks/20/tok/messages/@original')
	assert rec.requests.last().body.contains('{"attachments":[{"id":"0","filename":"card.png","description":"Page 2"}]}')
	c.messages.edit(discord.Snowflake{ value: 40 }, discord.Snowflake{ value: 55 }, attachments: [])!
	assert rec.requests.last().body == '{"attachments":[]}'
}

enum Mood {
	happy  @[Label: 'Happy']
	tired
}

@[Modal(custom_id: 'feedback', title: 'Your feedback')]
struct Feedback {
mut:
	text  string  @[Label: 'Tell us'; MaxLength: 500; Paragraph]
	email ?string @[Desc: 'We answer there'; Label: 'Email']
	mood  ?Mood   @[Label: 'Mood']
}

fn (f Feedback) submit(mut ctx ModalContext) ! {
	ctx.write(content: '${f.text}|${f.email or { '-' }}|${f.mood or { Mood.happy }}')!
}

fn test_a_modal_is_built_from_its_fields() ! {
	mut c, rec := recording_client()
	mut ctx := &InteractionContext{
		interaction: json2.decode[discord.Interaction](interaction(.application_command, '{"id":"1","name":"x","type":1}'))!
		client:      c
	}
	ctx.modal(Feedback{
		email: 'ana@x.dev'
	})!
	assert last_body(rec) == '{"type":9,"data":{"custom_id":"feedback","title":"Your feedback","components":[{"type":18,"label":"Tell us","component":{"type":4,"custom_id":"text","style":2,"required":true,"max_length":500}},{"type":18,"label":"Email","description":"We answer there","component":{"type":4,"custom_id":"email","style":1,"required":false,"value":"ana@x.dev"}},{"type":18,"label":"Mood","component":{"type":3,"custom_id":"mood","required":false,"options":[{"label":"Happy","value":"happy"},{"label":"tired","value":"tired"}]}}]}}'
	ctx.modal(Feedback{}) or { assert err.msg().contains('first answer') }
}

fn test_a_submitted_modal_fills_the_form() {
	mut c, rec := recording_client()
	c.modals.add(Feedback{})
	c.handle_interaction(interaction(.modal_submit, '{"custom_id":"feedback","components":[{"type":18,"id":1,"component":{"type":4,"id":2,"custom_id":"text","value":"great"}},{"type":18,"id":3,"component":{"type":4,"id":4,"custom_id":"email","value":""}},{"type":18,"id":5,"component":{"type":3,"id":6,"custom_id":"mood","values":["tired"]}}]}'))
	assert last_body(rec) == '{"type":4,"data":{"content":"great|-|tired"}}'
	// Older modals send their inputs inside action rows.
	c.handle_interaction(interaction(.modal_submit, '{"custom_id":"feedback","components":[{"type":1,"components":[{"type":4,"custom_id":"text","value":"old"}]}]}'))
	assert last_body(rec) == '{"type":4,"data":{"content":"old|-|happy"}}'
}

enum Day {
	monday  @[Label: 'Monday']
	tuesday
	wednesday
}

@[Modal(custom_id: 'pickers', title: 'Pick')]
struct Pickers {
mut:
	who   discord.User         @[Label: 'Who'; Placeholder: 'Someone']
	roles ?[]discord.Role      @[Label: 'Roles'; Max: 3]
	where []discord.Channel    @[Channels: 'guild_text,guild_voice'; Label: 'Where']
	any   ?discord.Mentionable @[Label: 'Any']
	staff []discord.Member     @[Label: 'Staff'; Min: 2]
}

fn (p Pickers) submit(mut ctx ModalContext) ! {
	roles := p.roles or { []discord.Role{} }
	any := if m := p.any { m.id.str() } else { '-' }
	ctx.write(
		content: '${p.who.username}|${roles.map(it.name)}|${p.where.map(it.id.str())}|${any}|${p.staff.map((it.user or {
			discord.User{}
		}).username)}'
	)!
}

@[Modal(custom_id: 'choices', title: 'Choose')]
struct Choices {
	note string // a dependency: no @[Label]
mut:
	day    Day           @[Label: 'Day'; Radio]
	days   []Day         @[Checkboxes; Label: 'Days'; Max: 2]
	moods  ?[]Mood       @[Label: 'Moods']
	agree  bool          @[Label: 'Agree']
	accent discord.Color @[Label: 'Accent']
}

fn (c Choices) submit(mut ctx ModalContext) ! {
	moods := c.moods or { []Mood{} }
	ctx.write(content: '${c.note}|${c.day}|${c.days}|${moods}|${c.agree}|${c.accent}')!
}

@[Modal(custom_id: 'files', title: 'Send')]
struct Files {
mut:
	logo   discord.Attachment    @[FileTypes: 'image, .svg'; Label: 'Logo']
	extra  ?[]discord.Attachment @[Label: 'More']
	banner ?discord.Color        @[Label: 'Banner']
}

fn (f Files) submit(mut ctx ModalContext) ! {
	extra := f.extra or { []discord.Attachment{} }
	banner := if color := f.banner { color.str() } else { 'none' }
	ctx.write(content: '${f.logo.filename}|${extra.map(it.filename)}|${banner}')!
}

fn components_of[T](form T) []discord.Component {
	return (modal_json(form, OpenModal{}) or { panic(err) }).components
}

fn test_a_modal_has_an_input_for_each_type() {
	assert json2.encode(components_of(Pickers{
		who: discord.User{
			id: discord.Snowflake{7}
		}
	})) == '[{"type":18,"label":"Who","component":{"type":5,"custom_id":"who","placeholder":"Someone","required":true,"default_values":[{"id":"7","type":"user"}]}},{"type":18,"label":"Roles","component":{"type":6,"custom_id":"roles","max_values":3,"required":false}},{"type":18,"label":"Where","component":{"type":8,"custom_id":"where","max_values":25,"required":true,"channel_types":[0,2]}},{"type":18,"label":"Any","component":{"type":7,"custom_id":"any","required":false}},{"type":18,"label":"Staff","component":{"type":5,"custom_id":"staff","min_values":2,"max_values":25,"required":true}}]'
	assert json2.encode(components_of(Choices{
		days:  [.tuesday]
		agree: true
	})) == '[{"type":18,"label":"Day","component":{"type":21,"custom_id":"day","required":true,"options":[{"label":"Monday","value":"monday"},{"label":"tuesday","value":"tuesday"},{"label":"wednesday","value":"wednesday"}]}},{"type":18,"label":"Days","component":{"type":22,"custom_id":"days","max_values":2,"required":true,"options":[{"label":"Monday","value":"monday"},{"label":"tuesday","value":"tuesday","default":true},{"label":"wednesday","value":"wednesday"}]}},{"type":18,"label":"Moods","component":{"type":3,"custom_id":"moods","max_values":2,"required":false,"options":[{"label":"Happy","value":"happy"},{"label":"tired","value":"tired"}]}},{"type":18,"label":"Agree","component":{"type":23,"custom_id":"agree","default":true}},{"type":18,"label":"Accent","component":{"type":28,"custom_id":"accent","required":true}}]'
	assert json2.encode(components_of(Files{
		banner: discord.Color{}
	})) == '[{"type":18,"label":"Logo","component":{"type":19,"custom_id":"logo","required":true,"file_types":["image",".svg"]}},{"type":18,"label":"More","component":{"type":19,"custom_id":"extra","max_values":10,"required":false}},{"type":18,"label":"Banner","component":{"type":28,"custom_id":"banner","required":false,"default":0}}]'
}

fn test_a_submitted_modal_fills_every_type() {
	mut c, rec := recording_client()
	c.modals.add(Pickers{})
	c.modals.add(Choices{
		note: 'dep'
	})
	c.modals.add(Files{})
	users := '"users":{"7":{"id":"7","username":"ana"},"8":{"id":"8","username":"bob"}},"members":{"7":{"roles":[]},"8":{"roles":[]}}'
	c.handle_interaction(interaction(.modal_submit, '{"custom_id":"pickers","components":[{"type":18,"component":{"type":5,"custom_id":"who","values":["7"]}},{"type":18,"component":{"type":6,"custom_id":"roles","values":["31","32"]}},{"type":18,"component":{"type":8,"custom_id":"where","values":["40"]}},{"type":18,"component":{"type":7,"custom_id":"any","values":["31"]}},{"type":18,"component":{"type":5,"custom_id":"staff","values":["8","7"]}}],"resolved":{${users},"roles":{"31":{"id":"31","name":"mods"},"32":{"id":"32","name":"vips"}},"channels":{"40":{"id":"40","type":0,"name":"general"}}}}'))
	assert answer_text(rec) == "ana|['mods', 'vips']|['40']|31|['bob', 'ana']"
	// What was left empty comes as an empty list.
	c.handle_interaction(interaction(.modal_submit, '{"custom_id":"pickers","components":[{"type":18,"component":{"type":5,"custom_id":"who","values":["7"]}},{"type":18,"component":{"type":6,"custom_id":"roles","values":[]}},{"type":18,"component":{"type":8,"custom_id":"where","values":["40"]}},{"type":18,"component":{"type":7,"custom_id":"any","values":[]}},{"type":18,"component":{"type":5,"custom_id":"staff","values":["8","7"]}}],"resolved":{${users},"channels":{"40":{"id":"40","type":0,"name":"general"}}}}'))
	assert answer_text(rec) == "ana|[]|['40']|-|['bob', 'ana']"
	c.handle_interaction(interaction(.modal_submit, '{"custom_id":"choices","components":[{"type":18,"component":{"type":21,"custom_id":"day","value":"tuesday"}},{"type":18,"component":{"type":22,"custom_id":"days","values":["monday","wednesday"]}},{"type":18,"component":{"type":3,"custom_id":"moods","values":["tired"]}},{"type":18,"component":{"type":23,"custom_id":"agree","value":true}},{"type":18,"component":{"type":28,"custom_id":"accent","value":16777215}}]}'))
	assert answer_text(rec) == 'dep|tuesday|[monday, wednesday]|[tired]|true|#ffffff'
	c.handle_interaction(interaction(.modal_submit, '{"custom_id":"files","components":[{"type":18,"component":{"type":19,"custom_id":"logo","values":["91"]}},{"type":18,"component":{"type":19,"custom_id":"extra","values":[]}},{"type":18,"component":{"type":28,"custom_id":"banner","value":null}}],"resolved":{"attachments":{"91":{"id":"91","filename":"logo.png","size":3,"url":"u","proxy_url":"p"}}}}'))
	assert answer_text(rec) == 'logo.png|[]|none'
	c.handle_interaction(interaction(.modal_submit, '{"custom_id":"files","components":[{"type":18,"component":{"type":19,"custom_id":"logo","values":["91"]}},{"type":18,"component":{"type":28,"custom_id":"banner","value":0}}],"resolved":{"attachments":{"91":{"id":"91","filename":"logo.png","size":3,"url":"u","proxy_url":"p"}}}}'))
	assert answer_text(rec) == 'logo.png|[]|#000000'
}

// answer_text is the content of the last answer to an interaction.
fn answer_text(rec &Recorder) string {
	sent := json2.decode[Callback[MessagePayload]](last_body(rec)) or { return last_body(rec) }
	return sent.data.content or { '' }
}

// wait_collector blocks until a wait_for has registered, so a test dispatches after it.
fn wait_collector(mut c Client) {
	for _ in 0 .. 200 {
		c.mu.lock()
		n := c.collectors['INTERACTION_CREATE'].len
		c.mu.unlock()
		if n > 0 {
			return
		}
		time.sleep(5 * time.millisecond)
	}
	panic('no collector registered')
}

fn test_wait_for_component_takes_the_click_from_the_handlers() ! {
	mut c, rec := recording_client()
	c.components.add(Confirm{})
	mut ctx := &InteractionContext{
		interaction: json2.decode[discord.Interaction](interaction(.application_command, '{"id":"1","name":"x","type":1}'))!
		client:      c
	}
	got := chan string{cap: 1}
	spawn fn (mut ctx InteractionContext, got chan string) {
		mut click := ctx.wait_for_component(
			message_id: discord.Snowflake{55}
			timeout:    2 * time.second
		) or {
			got <- 'timeout'
			return
		}
		click.update(content: 'clicked ${click.custom_id}') or {}
		got <- click.custom_id
	}(mut ctx, got)
	wait_collector(mut c)
	// A click by someone else is not for this wait; it goes to the handlers.
	c.dispatch(0, 'INTERACTION_CREATE', interaction(.message_component, '{"custom_id":"confirm","component_type":2}').replace('"id":"7","username":"ana"',
		'"id":"8","username":"bob"'))
	assert c.interaction_jobs.len == 1
	c.dispatch(0, 'INTERACTION_CREATE', interaction(.message_component, '{"custom_id":"confirm","component_type":2}'))
	assert <-got == 'confirm'
	assert c.interaction_jobs.len == 1
	assert last_body(rec) == '{"type":7,"data":{"content":"clicked confirm"}}'
}

fn test_wait_for_component_times_out() ! {
	mut c, _ := recording_client()
	mut ctx := &InteractionContext{
		interaction: json2.decode[discord.Interaction](interaction(.application_command, '{"id":"1","name":"x","type":1}'))!
		client:      c
	}
	started := time.now()
	assert ctx.wait_for_component(message_id: discord.Snowflake{55}, timeout: 50 * time.millisecond) == none
	assert time.since(started) >= 50 * time.millisecond
}

fn test_wait_for_modal_returns_the_filled_form() ! {
	mut c, rec := recording_client()
	mut ctx := &InteractionContext{
		interaction: json2.decode[discord.Interaction](interaction(.application_command, '{"id":"1","name":"x","type":1}'))!
		client:      c
	}
	got := chan string{cap: 1}
	spawn fn (mut ctx InteractionContext, got chan string) {
		form, mut sent := ctx.wait_for_modal(Feedback{}, 2 * time.second) or {
			got <- 'timeout'
			return
		}
		sent.write(content: 'thanks') or {}
		got <- form.text
	}(mut ctx, got)
	wait_collector(mut c)
	assert rec.requests[0].body.starts_with('{"type":9,')
	c.dispatch(0, 'INTERACTION_CREATE', interaction(.modal_submit, '{"custom_id":"feedback","components":[{"type":18,"component":{"type":4,"custom_id":"text","value":"hello"}}]}'))
	assert <-got == 'hello'
	assert c.interaction_jobs.len == 0
	assert last_body(rec) == '{"type":4,"data":{"content":"thanks"}}'
}
