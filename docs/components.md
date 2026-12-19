# Components and modals

Components are the buttons, selects and layout blocks of a message; modals are forms that pop
up. `veyfert.discord` builds them, handlers are structs routed by `custom_id`, and a modal is a
struct whose fields are its inputs.

```v
import os
import time
import veyfert
import veyfert.discord

@[veyfert.Declare(name: 'vote', description: 'Starts a vote')]
struct StartVote {}

fn (c StartVote) run(mut ctx veyfert.CommandContext) ! {
	ctx.write(
		content:    'Pizza or tacos?'
		components: [
			discord.action_row(discord.button(style: .primary, label: 'Pizza', custom_id: 'vote:pizza'),
				discord.button(style: .success, label: 'Tacos', custom_id: 'vote:tacos')),
			discord.action_row(discord.string_select(
				custom_id:   'vote:menu'
				placeholder: 'Or something else'
				options:     [discord.SelectOption{
					label: 'Sushi'
					value: 'sushi'
				}, discord.SelectOption{
					label: 'Salad'
					value: 'salad'
				}]
			)),
		]
	)!
}

// Vote gets every custom_id that starts with 'vote:'.
@[veyfert.CustomIdPrefix('vote:')]
struct Vote {}

fn (h Vote) run(mut ctx veyfert.ComponentContext) ! {
	choice := if ctx.values.len > 0 { ctx.values[0] } else { ctx.custom_id.all_after(':') }
	ctx.update(content: '${ctx.author().username} voted ${choice}', components: [])!
}

enum Mood {
	happy @[veyfert.Label: 'Happy']
	tired @[veyfert.Label: 'Tired']
}

// Feedback is a modal: fields with a Label are its inputs.
@[veyfert.Modal(custom_id: 'feedback', title: 'Your feedback')]
struct Feedback {
mut:
	text    string              @[veyfert.Label: 'Tell us'; veyfert.MaxLength: 500; veyfert.Paragraph]
	email   ?string             @[veyfert.Desc: 'In case you want an answer'; veyfert.Label: 'Email']
	mood    ?Mood               @[veyfert.Label: 'How are you?'; veyfert.Radio]
	about   ?[]discord.Channel  @[veyfert.Channels: 'guild_text'; veyfert.Label: 'Which channels?'; veyfert.Max: 3]
	capture ?discord.Attachment @[veyfert.FileTypes: 'image'; veyfert.Label: 'A screenshot']
}

fn (f Feedback) submit(mut ctx veyfert.ModalContext) ! {
	ctx.write(content: 'Thanks: "${f.text}" (${f.mood or { Mood.happy }})', ephemeral: true)!
}

@[veyfert.Declare(name: 'feedback', description: 'Opens a form')]
struct AskFeedback {}

fn (c AskFeedback) run(mut ctx veyfert.CommandContext) ! {
	ctx.modal(Feedback{})!
}

@[veyfert.Declare(name: 'confirm', description: 'Asks before doing it')]
struct Confirm {}

fn (c Confirm) run(mut ctx veyfert.CommandContext) ! {
	ctx.write(
		content:    'Are you sure?'
		components: [
			discord.action_row(discord.button(style: .danger, label: 'Yes', custom_id: 'confirm:yes'),
				discord.button(label: 'No', custom_id: 'confirm:no')),
		]
	)!
	// The click goes to this command, not to the handlers.
	mut click := ctx.wait_for_component(timeout: 30 * time.second) or {
		ctx.edit_response(content: 'Time is up.', components: [])!
		return
	}
	click.update(content: if click.custom_id == 'confirm:yes' { 'Done.' } else { 'Cancelled.' }, components: [])!
}

fn main() {
	mut bot := veyfert.new_client(token: os.getenv('DISCORD_TOKEN'))
	bot.commands.add(StartVote{})
	bot.commands.add(AskFeedback{})
	bot.commands.add(Confirm{})
	bot.components.add(Vote{})
	bot.modals.add(Feedback{})
	bot.upload_commands()!
	bot.run()!
}
```

## Building components

`veyfert.discord` has a constructor per component:

| Constructor | Component |
|---|---|
| `action_row(components...)` | A row of up to 5 buttons and overflow menus, or one select |
| `button(style:, label:, custom_id:, url:, emoji:, disabled:)` | A button; with `url` it is a link button |
| `string_select(custom_id:, options:, placeholder:, min_values:, max_values:)` | A select of your options |
| `user_select`, `role_select`, `mentionable_select`, `channel_select` | Selects that Discord fills; `default_values` preselects, `channel_types` filters |
| `overflow_menu(groups...)` | A "…" button that opens up to 8 actions, in a row or beside a `section`; veyfert sends it as v2 |

Components v2 lay out a whole message. veyfert sets the IS_COMPONENTS_V2 flag when it sees one:

```v
ctx.write(
	components: [
		discord.container([
			discord.section(['## veyfert', 'Components v2 from V structs'], discord.thumbnail('https://vlang.io/img/v-logo.png')),
			discord.separator(),
			discord.text_display('A message made of blocks.'),
			discord.media_gallery(discord.MediaItem{
				media: discord.Media{
					url: 'attachment://chart.png'
				}
			}),
			discord.action_row(discord.button(label: 'V', url: 'https://vlang.io')),
		], accent_color: 0x5865F2),
	]
)!
```

`text_display`, `section`, `thumbnail`, `media_gallery`, `file_component`, `separator`,
`container` and `collapsible` are the v2 blocks. A thumbnail has a `size`, from `.small` to
`.large`.

A collapsible has rows that open on a click, and an overflow menu has actions in groups:

```v
ctx.write(
	components: [
		discord.section(['## Release 2.0'], discord.overflow_menu(discord.MenuGroup{
			label: 'Release'
			items: [
				discord.menu_item(label: 'Announce', custom_id: 'release:announce'),
				discord.menu_item(label: 'Changelog', url: 'https://vlang.io'),
			]
		}, discord.MenuGroup{
			items: [discord.menu_item(label: 'Delete', custom_id: 'release:delete', style: .danger)]
		})),
		discord.collapsible(discord.CollapsibleItem{
			label:      'What is new'
			expanded:   true
			components: [discord.text_display('Collapsibles, menus and colors.')]
		}, discord.CollapsibleItem{
			label:       'Fixes'
			description: 'Four of them'
			components:  [discord.text_display('The details.')]
		}),
	]
)!
```

A menu item with a `custom_id` reaches the component handlers as a button does.

The inputs of modals come from the fields of a struct ([below](#modals)). `discord.label`,
`text_input`, `file_upload`, `radio_group`, `checkbox_group`, `checkbox` and `color_picker`
build them by hand.

## Handlers

A handler is a struct with a route and `run(mut ctx veyfert.ComponentContext) !`, added with
`bot.components.add(Handler{})`:

| Route | Matches |
|---|---|
| `@[veyfert.CustomId('id')]` | That custom_id |
| `@[veyfert.CustomIdPrefix('vote:')]` | Every custom_id that starts with it |
| `@[veyfert.CustomIdRegex('^page:[0-9]+$')]` | Every custom_id the expression finds (V's `regex` syntax) |

Exact IDs win, then prefixes (the longest first), then expressions in the order they were added.
A handler's `filter(mut ctx veyfert.ComponentContext) bool` method may pass on an interaction,
and the next match is tried:

```v
@[veyfert.CustomIdPrefix('admin:')]
struct AdminButtons {}

fn (h AdminButtons) filter(mut ctx veyfert.ComponentContext) bool {
	return ctx.author().id == discord.Snowflake{80351110224678912}
}

fn (h AdminButtons) run(mut ctx veyfert.ComponentContext) ! {
	ctx.update(content: 'Admin pressed ${ctx.custom_id}')!
}
```

`ctx.custom_id` is the whole ID, so data can travel in it: `'vote:42'`. `ctx.values` has what a
select picked: option values, or user, role or channel IDs. `ctx.update(opts)!` edits the
message as the answer, and `ctx.defer_update()!` acknowledges the click; the other answers of
[responses.md](responses.md) work too.

Like a command's, a handler's fields travel with every copy, and fields whose type is a
`HandlerGuard` are guards (see [guards.md](guards.md#guards-for-components-and-modals)).
Handlers have `on_before_guards`, `on_guard_stop`, `on_guard_error`, `on_run_error`,
`on_after_run` and `on_internal_error` hooks.

## Modals

A modal is a struct with `@[veyfert.Modal(custom_id: 'id', title: 'Title')]`. Its fields with
`@[veyfert.Label: '...']` are its inputs, from 1 to 5. The type sets the input, and `?T` makes it
optional:

| Field type | Input | Attributes |
|---|---|---|
| `string` | A line of text | `Paragraph` for several lines, `Placeholder`, `MinLength`, `MaxLength` |
| `string` with `Select`, or `[]string` | A select of choices given [when the modal opens](#choices-known-when-it-opens) | `Placeholder`, `Min`, `Max`, `Radio`, `Checkboxes` |
| an enum | A select with its values | `Placeholder`, or `Radio` for a radio group (2 to 10 values) |
| a list of an enum | A select of several values | `Placeholder`, `Min`, `Max`, or `Checkboxes` for a checkbox group (up to 10 values) |
| `bool` | A checkbox | |
| `discord.User`, `Member`, `Role`, `Channel`, `Mentionable` | A select of one | `Placeholder`, `Channels` for the channel types |
| a list of one of those | A select of several, up to 25 | The same, `Min` and `Max` |
| `discord.Attachment`, or a list of it | A file upload, of up to 10 files | `FileTypes`, `Min` and `Max` |
| `discord.Color` | A color picker; `color.value` is its RGB number, and as text it is `#5865f2` | |

`Desc` adds a line under any label, and `@[veyfert.Label: 'Text']` on an enum's value changes what
users read. `@[veyfert.TextDisplay: '...']` shows a text above the input, with Discord's markdown; it
counts for the limit of 5. Other types do not compile.

- `ctx.modal(Feedback{})!` opens it as the answer to a command or a component, prefilled with the
  fields' values.
- `bot.modals.add(Feedback{})` routes its submissions to `submit(mut ctx veyfert.ModalContext) !`,
  with the fields filled.
- `ctx.modal(Feedback{}, custom_id: 'feedback:42')!` opens it with another ID, carrying data.
  Add `@[veyfert.CustomIdRegex('^feedback:')]` to the modal type to route those, and read
  `ctx.custom_id` in `submit`.

### Choices known when it opens

The choices of an enum are fixed when the bot is compiled. When they come from a database or from
the user, the field is a `string` with `@[veyfert.Select]` or `@[veyfert.Radio]`, or a `[]string` to
pick several, and `ctx.modal` takes their `choices` by the name of the field:

```v
import os
import veyfert
import veyfert.discord

@[veyfert.Modal(custom_id: 'equip', title: 'Equip')]
struct Equip {
mut:
	character string   @[veyfert.Label: 'Character'; veyfert.Select; veyfert.TextDisplay: 'You have no **gold** left.']
	items     []string @[veyfert.Checkboxes; veyfert.Label: 'Items'; veyfert.Max: 3]
}

fn (e Equip) submit(mut ctx veyfert.ModalContext) ! {
	ctx.write(content: '${e.character} takes ${e.items.join(' and ')}', ephemeral: true)!
}

@[veyfert.Declare(name: 'equip', description: 'Gives items to a character')]
struct EquipCommand {}

fn (c EquipCommand) run(mut ctx veyfert.CommandContext) ! {
	// In a real bot, from its database.
	characters := {
		'7': 'Ana the rogue'
		'9': 'Bo the mage'
	}
	mut options := []discord.SelectOption{}
	for id, name in characters {
		options << discord.SelectOption{
			label: name
			value: id
		}
	}
	ctx.modal(Equip{
		character: '9' // already picked
	},
		choices: {
			'character': options
			'items':     ['axe', 'bow', 'rope'].map(discord.SelectOption{
				label: it
				value: it
			})
		}
		texts:   {
			'character': 'You have **12** gold.'
		}
	)!
}

fn main() {
	mut bot := veyfert.new_client(token: os.getenv('DISCORD_TOKEN'))
	bot.commands.add(EquipCommand{})
	bot.modals.add(Equip{})
	bot.upload_commands()!
	bot.run()!
}
```

- The field gets the `value` of what the user picked, and a value in the form preselects it.
- `texts` replaces the text above a field, or adds one, by the name of the field.
- `ctx.modal` returns an error, and opens nothing, when a field has no choices or more than Discord
  takes: 25 in a select, 2 to 10 in a radio group and up to 10 checkboxes. Check for an empty list
  before, to tell the user.

### A modal built by hand

`ctx.open_modal` opens any modal made with the constructors of `veyfert.discord`, such as one whose
inputs change. Its handler is a struct with `@[veyfert.CustomId('id')]` or
`@[veyfert.CustomIdRegex('^id:')]` and a `submit` method, and reads what was sent by `custom_id`:

```v
import os
import veyfert
import veyfert.discord

@[veyfert.Declare(name: 'quiz', description: 'Asks some questions')]
struct Quiz {}

fn (q Quiz) run(mut ctx veyfert.CommandContext) ! {
	mut components := [discord.text_display('**Two** questions.')]
	for i, question in ['What is V?', 'And veyfert?'] {
		components << discord.label(question, discord.text_input(custom_id: 'answer:${i}', style: .short), none)
	}
	components << discord.label('Who helped you?', discord.user_select(custom_id: 'helpers', required: false, max_values: 3), none)
	ctx.open_modal(custom_id: 'quiz', title: 'Quiz', components: components)!
}

@[veyfert.CustomId('quiz')]
struct QuizAnswers {}

fn (q QuizAnswers) submit(mut ctx veyfert.ModalContext) ! {
	first := ctx.value('answer:0') or { 'nothing' }
	helpers := ctx.read[discord.User]('helpers')!
	ctx.write(content: 'You said "${first}", with ${helpers.len} helpers.', ephemeral: true)!
}

fn main() {
	mut bot := veyfert.new_client(token: os.getenv('DISCORD_TOKEN'))
	bot.commands.add(Quiz{})
	bot.modals.add(QuizAnswers{})
	bot.upload_commands()!
	bot.run()!
}
```

- `ctx.value(custom_id)` is the first value, as text, or none when it was left empty.
- `ctx.read[T](custom_id)!` gives every value as a `string`, a `bool`, an enum, a `discord.Color`,
  `User`, `Member`, `Role`, `Channel`, `Mentionable` or `Attachment`.
- `ctx.inputs` is all that was sent, as text.

## Waiting inside a command

- `ctx.wait_for_component(timeout:, message_id:, custom_id:, anyone:)` waits for the next click
  on the answer's components, by the author unless `anyone`, and returns its context, or `none`.
- `ctx.wait_for_modal(Form{}, timeout)` opens the form's modal as the answer, waits for the
  author to send it, and returns the filled form and the context to answer the submission, or
  `none`. It takes the same `choices`, `texts` and `custom_id` as `ctx.modal` after the timeout.
- `ctx.wait_for_submission('quiz', timeout)` waits for a modal that `ctx.open_modal` opened.

```v
form, mut submitted := ctx.wait_for_modal(Feedback{}, 2 * time.minute) or { return }
submitted.write(content: 'Got: ${form.text}', ephemeral: true)!
```

Interactions taken this way skip the handlers, though `bot.on` and `bot.on_raw` still see them. Each
one goes to a single wait, the last that started. Discord does not tell when a user closes a modal:
that wait lasts until its timeout, and if they open the modal again, the new wait gets the answer.

## Collecting clicks

`ctx.collect_components(each, opts)` runs `each` for every click on the answer's components until
the collection ends, and returns why (`.timeout`, `.idle`, `.max` or `.stopped`):

```v
mut page := 0
why := ctx.collect_components(fn [mut page] (mut c veyfert.ComponentContext) ! {
	if c.custom_id == 'page:stop' {
		c.update(components: [])!
		return veyfert.stop()
	}
	page++
	c.update(content: 'Page ${page}')!
}, idle: time.minute, max: 20)
```

`veyfert.CollectComponents` has `timeout` (1 minute), `idle`, `max`, `message_id`, `custom_id`
and `anyone`.

## Polls

```v
ctx.write(poll: discord.poll('Pizza or tacos?', ['Pizza', 'Tacos'], 24, false))!
```

The arguments are the question, the answers, how many hours it lasts, and whether people may
pick more than one. Votes arrive as `discord.MessagePollVoteAdd` and `MessagePollVoteRemove`
events, with the `guild_message_polls` intent.
