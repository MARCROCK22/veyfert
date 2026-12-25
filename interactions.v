module veyfert

import regex
import time
import veyfert.discord

// CustomId routes the buttons and selects whose custom_id is `id` to this handler: a struct
// with `run(mut ctx ComponentContext) !`, added with `Client.components.add`. With
// `submit(mut ctx ModalContext) !` and `Client.modals.add`, it routes a modal built by hand.
@[attribute]
pub struct CustomId {
pub:
	id string
}

// CustomIdPrefix routes the components whose custom_id starts with `prefix`; `ctx.custom_id`
// has the whole ID, so one handler serves 'vote:1', 'vote:2'...
@[attribute]
pub struct CustomIdPrefix {
pub:
	prefix string
}

// CustomIdRegex routes the components, or modal submissions, whose custom_id matches a regular
// expression (V's `regex` syntax; it searches the ID, unless ^ or $ anchor it). Exact IDs win,
// then prefixes, then expressions in the order they were added; a handler's `filter` method may
// still pass on one, and the next one is tried.
@[attribute]
pub struct CustomIdRegex {
pub:
	pattern string
}

// regex_finds tells whether `pattern` matches somewhere in `text`.
// ponytail: compiles on every call, since a compiled regex.RE keeps state while it matches and
// handlers run on several threads; keep one per thread if this shows up in a profile.
fn regex_finds(pattern string, text string) bool {
	mut re := regex.regex_opt(pattern) or { return false }
	start, _ := re.find(text)
	return start >= 0
}

fn check_regex(pattern string, owner string) {
	regex.regex_opt(pattern) or {
		panic('veyfert: the @[CustomIdRegex] of ${owner} is not a valid expression: ${err}')
	}
}

// HandlerGuard is a guard for component and modal handlers: a field whose type implements it
// runs before `run` or `submit`, as a Guard does before a command. `stop()` ends silently, and
// `deny(reason)` answers with the reason, through `on_guard_stop` or `on_guard_error` when the
// handler has one.
pub interface HandlerGuard {
mut:
	check_handler(mut ctx InteractionContext) !
}

type HandlerGuardFn = fn (mut ctx InteractionContext) !

// StagedHandlerGuard is a guard of every component handler or modal, with its stage.
struct StagedHandlerGuard {
	stage GuardStage
	run   HandlerGuardFn = unsafe { nil }
}

fn staged_handler_guard[G HandlerGuard](g G) StagedHandlerGuard {
	return StagedHandlerGuard{
		stage: guard_stage(g)
		run:   fn [g] [G](mut ctx InteractionContext) ! {
			mut copy := g
			check_handler_guard(mut copy, mut ctx)!
		}
	}
}

// check_handler_guard runs a handler guard inside the guard wrappers, as check_guard does.
fn check_handler_guard[G HandlerGuard](mut g G, mut ctx InteractionContext) ! {
	if ctx.client.guard_wrappers.len == 0 {
		g.check_handler(mut ctx)!
		return
	}
	gp := &g
	cp := &ctx
	ctx.client.wrap_guard(cp, typeof[G]().name, fn [gp, cp] [G]() ! {
		mut guard := unsafe { gp }
		mut context := unsafe { cp }
		guard.check_handler(mut context)!
	})!
}

// ComponentContext is what a component handler receives: a click or a pick.
@[heap]
pub struct ComponentContext {
	InteractionContext
pub:
	custom_id string
	values    []string // what a select picked: option values, or user, role or channel IDs
}

// ModalContext is what a modal's `submit` receives.
@[heap]
pub struct ModalContext {
	InteractionContext
pub:
	custom_id string
	// inputs is what was sent, as text, by the custom_id of each input: the field's name in the
	// modals made from a struct. One left empty has no values.
	inputs map[string][]string
}

// value is what the user wrote or picked in an input, as text; none when they left it empty. A
// checkbox gives 'true' or 'false'.
pub fn (ctx &ModalContext) value(custom_id string) ?string {
	values := ctx.inputs[custom_id] or { return none }
	if values.len == 0 || values[0] == '' {
		return none
	}
	return values[0]
}

// read gives every value of an input as T: `string`, `bool`, an enum, `discord.Color`, `User`,
// `Member`, `Role`, `Channel`, `Mentionable` or `Attachment`. An input left empty gives none.
pub fn (ctx &ModalContext) read[T](custom_id string) ![]T {
	$if T !is string && T !is bool && T !is $enum && T !is discord.Color && T !is discord.User && T !is discord.Member && T !is discord.Role && T !is discord.Channel && T !is discord.Mentionable && T !is discord.Attachment {
		$compile_error('veyfert: read gives string, bool, an enum, discord.Color, User, Member, Role, Channel, Mentionable or Attachment')
	}
	return read_values[T](ctx.inputs[custom_id] or { []string{} }, ctx.resolved())!
}

// update edits the message of the component, or of the component that opened the modal, as
// the answer to the interaction.
pub fn (mut ctx InteractionContext) update(opts MessageOptions) ! {
	if ctx.message != none {
		return error('veyfert: a prefix command cannot answer with this; it has no interaction')
	}
	if ctx.replied {
		return error('veyfert: this interaction was already answered; use edit_response')
	}
	ctx.callback(.update_message, message_payload(opts)!, opts.files)!
	ctx.replied = true
}

// defer_update answers without changing the message yet; `edit_response` edits it later.
pub fn (mut ctx InteractionContext) defer_update() ! {
	if ctx.message != none {
		return error('veyfert: a prefix command cannot answer with this; it has no interaction')
	}
	if ctx.replied {
		return error('veyfert: this interaction was already answered')
	}
	ctx.callback(.deferred_update_message, MessagePayload{}, [])!
	ctx.replied = true
}

struct ModalJson {
mut:
	custom_id  string
	title      string
	components []discord.Component
}

// modal opens the modal that `form`'s type declares; fields with a value prefill their inputs.
// A modal must be the first answer to an interaction.
pub fn (mut ctx InteractionContext) modal[T](form T, opts OpenModal) ! {
	mut json := modal_json(form, opts)!
	if id := opts.custom_id {
		json.custom_id = id
	}
	ctx.send_modal(json)!
}

// ModalOptions is a modal built by hand, with the constructors of `veyfert.discord`.
@[params]
pub struct ModalOptions {
pub:
	custom_id  string @[required]
	title      string @[required]
	components []discord.Component // 1 to 5: inputs inside `discord.label`, and text displays
}

// open_modal opens a modal built by hand, for what a struct cannot declare. Its submission goes to
// the handler with that @[CustomId], or to `wait_for_submission`.
pub fn (mut ctx InteractionContext) open_modal(opts ModalOptions) ! {
	json := ModalJson{
		custom_id:  opts.custom_id
		title:      opts.title
		components: opts.components
	}
	ctx.send_modal(json)!
}

fn (mut ctx InteractionContext) send_modal(json ModalJson) ! {
	if ctx.message != none {
		return error('veyfert: a prefix command cannot answer with this; it has no interaction')
	}
	if ctx.replied {
		return error('veyfert: a modal must be the first answer to an interaction')
	}
	json.check()!
	ctx.callback(.modal, json, [])!
	ctx.replied = true
}

@[params]
pub struct OpenModal {
pub:
	// custom_id opens the modal with another ID, such as 'ban:123'; route its submissions with
	// @[CustomIdRegex] on the modal type.
	custom_id ?string
	// choices are the options of the texts with @[Select], @[Radio] or @[Checkboxes], and of the lists
	// of texts, by the name of their field.
	choices map[string][]discord.SelectOption
	// texts are shown above an input, by the name of its field, in place of its @[TextDisplay].
	texts map[string]string
}

@[params]
pub struct WaitComponent {
pub:
	timeout    time.Duration = time.minute
	message_id ?discord.Snowflake // the message with the components; by default, this interaction's answer
	custom_id  ?string            // only this component
	anyone     bool               // accept any user, not only the author of this interaction
}

// wait_for_component waits for a click or a pick on a message's components and returns the
// context to answer it; none after `timeout`. That interaction skips the component handlers.
pub fn (mut ctx InteractionContext) wait_for_component(opts WaitComponent) ?&ComponentContext {
	message_id := opts.message_id or { (ctx.fetch_response() or { return none }).id }
	user_id := ctx.author().id
	custom_id := opts.custom_id or { '' }
	anyone := opts.anyone
	i := ctx.client.wait_interaction(fn [message_id, user_id, custom_id, anyone] (i discord.Interaction) bool {
		message := i.message or { return false }
		data := i.data or { return false }
		return i.kind == .message_component && message.id == message_id
			&& (anyone || interaction_user(i).id == user_id)
			&& (custom_id == '' || data.custom_id or { '' } == custom_id)
	}, opts.timeout)?
	data := i.data or { discord.InteractionData{} }
	return &ComponentContext{
		interaction: i
		client:      ctx.client
		custom_id:   data.custom_id or { '' }
		values:      data.values
	}
}

@[params]
pub struct CollectComponents {
pub:
	timeout    time.Duration = time.minute // ends the collection this long after it starts; 0 never
	idle       time.Duration      // ends it after this long without a click; 0 never
	max        int                // ends it after this many clicks; 0 has no limit
	message_id ?discord.Snowflake // the message with the components; by default, this interaction's answer
	custom_id  ?string            // only this component
	anyone     bool               // accept any user, not only the author of this interaction
}

// collect_components runs `each` for every click or pick on a message's components, one at a
// time, until the collection ends, and returns why; those interactions skip the component
// handlers. `each` may return `veyfert.stop()` to end it.
pub fn (mut ctx InteractionContext) collect_components(each fn (mut c ComponentContext) !, opts CollectComponents) CollectStop {
	message_id := opts.message_id or {
		(ctx.fetch_response() or { return .timeout }).id
	}
	user_id := ctx.author().id
	custom_id := opts.custom_id or { '' }
	anyone := opts.anyone
	ch := chan discord.Interaction{cap: 64}
	id := ctx.client.add_collector('INTERACTION_CREATE', Collector(InteractionWait{
		filter: fn [message_id, user_id, custom_id, anyone] (i discord.Interaction) bool {
			message := i.message or { return false }
			data := i.data or { return false }
			return i.kind == .message_component && message.id == message_id
				&& (anyone || interaction_user(i).id == user_id)
				&& (custom_id == '' || data.custom_id or { '' } == custom_id)
		}
		ch:     ch
		many:   true
	}))
	defer {
		ctx.client.remove_collector('INTERACTION_CREATE', id)
	}
	client := ctx.client
	return drain(ch, Collect{
		timeout: opts.timeout
		idle:    opts.idle
		max:     opts.max
	}, fn [each, client] (i discord.Interaction) ! {
		data := i.data or { discord.InteractionData{} }
		mut cctx := &ComponentContext{
			interaction: i
			client:      client
			custom_id:   data.custom_id or { '' }
			values:      data.values
		}
		each(mut cctx)!
	}, ctx.client.logger)
}

// wait_for_modal opens `form`'s modal and waits for the author to send it. It returns the form
// filled and the context to answer the submission; none after `timeout`. That submission skips
// the modal handlers.
pub fn (mut ctx InteractionContext) wait_for_modal[T](form T, timeout time.Duration, opts OpenModal) ?(T, &ModalContext) {
	ctx.modal(form, opts) or {
		ctx.client.logger.error('${T.name}: the modal did not open: ${err}')
		return none
	}
	custom_id := opts.custom_id or { modal_id[T]() }
	sent := ctx.wait_for_submission(custom_id, timeout)?
	mut filled := form
	fill_modal(mut filled, sent.inputs, sent.resolved()) or { return none }
	return filled, sent
}

// wait_for_submission waits for the author to send the modal that `open_modal` opened with that
// `custom_id`, and returns the context to read and answer it; none after `timeout`. That submission
// skips the modal handlers.
pub fn (mut ctx InteractionContext) wait_for_submission(custom_id string, timeout time.Duration) ?&ModalContext {
	user_id := ctx.author().id
	i := ctx.client.wait_interaction(fn [custom_id, user_id] (i discord.Interaction) bool {
		data := i.data or { return false }
		return i.kind == .modal_submit && data.custom_id or { '' } == custom_id
			&& interaction_user(i).id == user_id
	}, timeout)?
	return ctx.client.modal_context(i, unsafe { nil })
}

fn interaction_user(i discord.Interaction) discord.User {
	if member := i.member {
		if user := member.user {
			return user
		}
	}
	return i.user or { discord.User{} }
}

interface ComponentInvoker {
	passes(mut ctx ComponentContext) bool
	invoke(mut ctx ComponentContext)
}

struct ComponentBound[T] {
	proto T
}

// invoke runs a component handler: its guards by stage, with on_before_guards ahead of the last
// one, `run` and on_after_run.
fn (b ComponentBound[T]) invoke(mut ctx ComponentContext) {
	mut handler := b.proto
	invoke_component(mut handler, mut ctx)
}

// invoke_component is a function on its own for the reason of `invoke_command`.
fn invoke_component[T](mut handler T, mut ctx ComponentContext) {
	guards := ctx.client.components.guards
	if !handler_guards(mut handler, mut ctx, guards, .before_permissions)
		|| !handler_guards(mut handler, mut ctx, guards, .before_options)
		|| !handler_before_guards(handler, mut ctx)
		|| !handler_guards(mut handler, mut ctx, guards, .after_options) {
		return
	}
	$for m in T.methods {
		$if m.name == 'run' {
			handler.run(mut ctx) or {
				handler_failed(handler, mut ctx, err)
				handler_after_run(handler, mut ctx, err)
				return
			}
			handler_after_run(handler, mut ctx, none)
		}
	}
}

// passes calls the handler's `filter(mut ctx) bool` when it has one.
fn (b ComponentBound[T]) passes(mut ctx ComponentContext) bool {
	$for m in T.methods {
		$if m.name == 'filter' {
			return b.proto.filter(mut ctx)
		}
	}
	return true
}

struct PrefixRoute {
	prefix  string
	invoker ComponentInvoker
	seq     int // the order routes were added in, which sorting by length loses
}

struct RegexRoute {
	pattern string
	invoker ComponentInvoker
}

// Components routes buttons and selects to their handlers.
pub struct Components {
mut:
	exact    map[string]ComponentInvoker
	prefixes []PrefixRoute // longest first
	regexes  []RegexRoute  // in the order they were added
	guards   []StagedHandlerGuard
	next_seq int
}

// use adds a guard that runs before every component handler, ahead of its own guards.
pub fn (mut r Components) use[G HandlerGuard](g G) {
	r.guards << staged_handler_guard(g)
}

// add registers a handler: a struct with @[CustomId] or @[CustomIdPrefix] and
// `run(mut ctx ComponentContext) !`. Its fields travel with every copy, like a command's.
pub fn (mut r Components) add[T](proto T) {
	if !has_method[T]('run') {
		panic('veyfert: the component handler ${T.name} needs a `run` method')
	}
	invoker := ComponentInvoker(ComponentBound[T]{proto})
	check_struct_name(invoker is ComponentBound[T], &invoker, T.name, 'Handler')
	mut routed := false
	$for a in T.attributes {
		$if a is CustomId {
			r.exact[a.id] = invoker
			routed = true
		} $else $if a is CustomIdPrefix {
			r.prefixes << PrefixRoute{a.prefix, invoker, r.next_seq}
			r.next_seq++
			r.prefixes.sort(a.prefix.len > b.prefix.len)
			routed = true
		} $else $if a is CustomIdRegex {
			check_regex(a.pattern, T.name)
			r.regexes << RegexRoute{a.pattern, invoker}
			routed = true
		}
	}
	if !routed {
		panic('veyfert: ${T.name} needs @[veyfert.CustomId(...)], @[veyfert.CustomIdPrefix(...)] or @[veyfert.CustomIdRegex(...)]')
	}
}

// candidates are the handlers whose route matches, in the order they are tried.
fn (r &Components) candidates(custom_id string) []ComponentInvoker {
	mut out := []ComponentInvoker{}
	if invoker := r.exact[custom_id] {
		out << invoker
	}
	for route in r.prefixes {
		if custom_id.starts_with(route.prefix) {
			out << route.invoker
		}
	}
	for route in r.regexes {
		if regex_finds(route.pattern, custom_id) {
			out << route.invoker
		}
	}
	return out
}

interface ModalInvoker {
	passes(mut ctx ModalContext) bool
	invoke(mut ctx ModalContext)
}

struct ModalBound[T] {
	proto T
}

fn (b ModalBound[T]) passes(mut ctx ModalContext) bool {
	$for m in T.methods {
		$if m.name == 'filter' {
			return b.proto.filter(mut ctx)
		}
	}
	return true
}

struct ModalRegexRoute {
	pattern string
	invoker ModalInvoker
}

// invoke runs a modal: the guards of the stages before the options, which here are its fields,
// then it fills them and runs on_before_guards, the other guards, `submit` and on_after_run.
fn (b ModalBound[T]) invoke(mut ctx ModalContext) {
	mut form := b.proto
	invoke_modal(mut form, mut ctx)
}

// invoke_modal is a function on its own for the reason of `invoke_command`.
fn invoke_modal[T](mut form T, mut ctx ModalContext) {
	guards := ctx.client.modals.guards
	if !handler_guards(mut form, mut ctx, guards, .before_permissions)
		|| !handler_guards(mut form, mut ctx, guards, .before_options) {
		return
	}
	fill_modal(mut form, ctx.inputs, ctx.resolved()) or {
		ctx.reply_error(content: 'Invalid form: ${err.msg()}.') or {}
		return
	}
	if !handler_before_guards(form, mut ctx)
		|| !handler_guards(mut form, mut ctx, guards, .after_options) {
		return
	}
	$for m in T.methods {
		$if m.name == 'submit' {
			form.submit(mut ctx) or {
				handler_failed(form, mut ctx, err)
				handler_after_run(form, mut ctx, err)
				return
			}
			handler_after_run(form, mut ctx, none)
		}
	}
}

// Modals routes modal submissions to the types that declare them.
pub struct Modals {
mut:
	by_id   map[string]ModalInvoker
	regexes []ModalRegexRoute
	guards  []StagedHandlerGuard
}

// use adds a guard that runs before every modal's `submit`, ahead of its own guards.
pub fn (mut r Modals) use[G HandlerGuard](g G) {
	r.guards << staged_handler_guard(g)
}

// add registers a modal type, whose `submit(mut ctx ModalContext) !` runs when a user sends it. A
// type without @[Modal] handles the modals that `open_modal` opens, by @[CustomId] or
// @[CustomIdRegex].
pub fn (mut r Modals) add[T](proto T) {
	if !has_method[T]('submit') {
		panic('veyfert: the modal ${T.name} needs a `submit` method')
	}
	invoker := ModalInvoker(ModalBound[T]{proto})
	check_struct_name(invoker is ModalBound[T], &invoker, T.name, 'Modal')
	mut routed := false
	if modal_id[T]() != '' {
		json := modal_json(proto, none) or { panic(err) }
		r.by_id[json.custom_id] = invoker
		routed = true
	}
	$for a in T.attributes {
		$if a is CustomId {
			r.by_id[a.id] = invoker
			routed = true
		} $else $if a is CustomIdRegex {
			check_regex(a.pattern, T.name)
			r.regexes << ModalRegexRoute{a.pattern, invoker}
			routed = true
		}
	}
	if !routed {
		panic('veyfert: ${T.name} needs @[veyfert.Modal(custom_id: ..., title: ...)], or @[veyfert.CustomId(...)] or @[veyfert.CustomIdRegex(...)] for a modal built by hand')
	}
}

// modal_id is the custom_id of a type's @[Modal], or '' when it has none.
fn modal_id[T]() string {
	$for a in T.attributes {
		$if a is Modal {
			return a.custom_id
		}
	}
	return ''
}

fn (r &Modals) candidates(custom_id string) []ModalInvoker {
	mut out := []ModalInvoker{}
	if invoker := r.by_id[custom_id] {
		out << invoker
	}
	for route in r.regexes {
		if regex_finds(route.pattern, custom_id) {
			out << route.invoker
		}
	}
	return out
}

// handler_before_guards calls on_before_guards when the handler has it; false means it failed.
fn handler_before_guards[T, C](handler T, mut ctx C) bool {
	$for m in T.methods {
		$if m.name == 'on_before_guards' {
			handler.on_before_guards(mut ctx) or {
				handler_internal_error(handler, mut ctx, 'on_before_guards', err)
				return false
			}
		}
	}
	return true
}

// handler_guards runs the guards of a stage: the global ones and then the handler's own; false
// means one stopped it.
fn handler_guards[T, C](mut handler T, mut ctx C, global []StagedHandlerGuard, stage GuardStage) bool {
	for g in global {
		if g.stage == stage {
			g.run(mut ctx.InteractionContext) or {
				handler_guard_failed(handler, mut ctx, err)
				return false
			}
		}
	}
	$for field in T.fields {
		$if field.typ is HandlerGuard {
			mut g := handler.$(field.name)
			if guard_stage(g) == stage {
				check_handler_guard(mut g, mut ctx.InteractionContext) or {
					handler_guard_failed(handler, mut ctx, err)
					return false
				}
				handler.$(field.name) = g
			}
		}
	}
	return true
}

// handler_guard_failed: a silent stop ends the handler, a deny goes to on_guard_error or is
// answered, and any other error is a failure of the handler.
fn handler_guard_failed[T, C](handler T, mut ctx C, failure IError) {
	if failure is GuardStop {
		if failure.silent() {
			return
		}
		$for m in T.methods {
			$if m.name == 'on_guard_stop' {
				handler.on_guard_stop(mut ctx, failure) or {
					handler_internal_error(handler, mut ctx, 'on_guard_stop', err)
				}
				return
			}
		}
		$for m in T.methods {
			$if m.name == 'on_guard_error' {
				handler.on_guard_error(mut ctx, failure.msg()) or {
					handler_internal_error(handler, mut ctx, 'on_guard_error', err)
				}
				return
			}
		}
		ctx.reply_error(content: failure.msg()) or {
			ctx.client.logger.error('${T.name}: the guard could not answer')
		}
		return
	}
	handler_failed(handler, mut ctx, failure)
}

// handler_failed calls the handler's `on_run_error` when it has one; otherwise it logs the error
// and tells the user something went wrong.
fn handler_failed[T, C](handler T, mut ctx C, failure IError) {
	$for m in T.methods {
		$if m.name == 'on_run_error' {
			handler.on_run_error(mut ctx, failure) or {
				handler_internal_error(handler, mut ctx, 'on_run_error', err)
			}
			return
		}
	}
	ctx.client.logger.error('${T.name}: ${failure}')
	ctx.reply_error(content: 'Something went wrong.') or {}
}

fn handler_after_run[T, C](handler T, mut ctx C, failure ?IError) {
	$for m in T.methods {
		$if m.name == 'on_after_run' {
			handler.on_after_run(mut ctx, failure) or {
				handler_internal_error(handler, mut ctx, 'on_after_run', err)
			}
		}
	}
}

// handler_internal_error handles an error that a hook returned: the handler's
// on_internal_error, or a log line.
fn handler_internal_error[T, C](handler T, mut ctx C, hook string, failure IError) {
	wrapped := error('${hook}: ${failure.msg()}')
	$for m in T.methods {
		$if m.name == 'on_internal_error' {
			handler.on_internal_error(mut ctx, wrapped) or {
				ctx.client.logger.error('on_internal_error of ${T.name}: ${err}')
			}
			return
		}
	}
	ctx.client.logger.error('${T.name}: ${wrapped}')
}

fn (mut c Client) run_component(i discord.Interaction, inline &InlineReply) {
	data := i.data or { return }
	custom_id := data.custom_id or { '' }
	mut ctx := &ComponentContext{
		interaction: i
		client:      c
		inline:      inline
		custom_id:   custom_id
		values:      data.values
	}
	for invoker in c.components.candidates(custom_id) {
		if invoker.passes(mut ctx) {
			invoker.invoke(mut ctx)
			return
		}
	}
	c.logger.warn('no handler for the component `${custom_id}`')
}

fn (mut c Client) run_modal(i discord.Interaction, inline &InlineReply) {
	data := i.data or { return }
	custom_id := data.custom_id or { '' }
	mut ctx := c.modal_context(i, inline)
	for invoker in c.modals.candidates(custom_id) {
		if invoker.passes(mut ctx) {
			invoker.invoke(mut ctx)
			return
		}
	}
	c.logger.warn('no handler for the modal `${custom_id}`')
}

fn (mut c Client) modal_context(i discord.Interaction, inline &InlineReply) &ModalContext {
	data := i.data or { discord.InteractionData{} }
	return &ModalContext{
		interaction: i
		client:      c
		inline:      inline
		custom_id:   data.custom_id or { '' }
		inputs:      modal_values(data.components or { discord.RawJson{} })
	}
}
