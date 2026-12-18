module veyfert

import json2
import veyfert.discord

// Modal declares a modal: the fields with @[Label] are its inputs, and `submit` runs with them
// filled when a user sends it. The field's type sets the input:
//
// - `string`: a text input.
// - an enum: a select, or a radio group with @[Radio]. A list of one picks several, in a select
//   or, with @[Checkboxes], in a checkbox group.
// - `bool`: a checkbox.
// - `discord.Color`: a color picker.
// - `discord.User`, `Member`, `Role`, `Channel` or `Mentionable`: a select of them, and a list
//   of them to pick several.
// - `discord.Attachment`: a file upload, and a list of them for several files.
//
// `?T` makes an input optional.
@[attribute]
pub struct Modal {
pub:
	custom_id string
	title     string
}

// Paragraph makes a modal text input span several lines.
@[attribute]
pub struct Paragraph {}

// Placeholder is the hint an empty modal text input or select shows.
@[attribute]
pub struct Placeholder {
pub:
	text string
}

// Radio shows a modal's enum as a radio group, with its 2 to 10 values in sight, not a select.
@[attribute]
pub struct Radio {}

// Checkboxes shows a modal's list of an enum as checkboxes, up to 10, not a select.
@[attribute]
pub struct Checkboxes {}

// FileTypes limits the files an attachment option or a modal's file upload takes, by extension:
// comma-separated 'image', 'video', 'audio' or extensions such as '.pdf', up to 10.
@[attribute]
pub struct FileTypes {
pub:
	types string
}

fn parse_file_types(types string) []string {
	return types.split(',').map(it.trim_space()).filter(it != '')
}

// ModalInput is what the attributes of a modal's field say about its input.
struct ModalInput {
mut:
	name          string
	label         string
	description   ?string
	placeholder   ?string
	style         discord.TextInputStyle = .short
	min_length    ?int
	max_length    ?int
	min           ?int
	max           ?int
	radio         bool
	checkboxes    bool
	channel_types []discord.ChannelType
	file_types    []string
	required      bool
}

// modal_json builds a modal from the fields of T that have @[Label], in their order.
fn modal_json[T](form T) ModalJson {
	mut m := ModalJson{}
	$for a in T.attributes {
		$if a is Modal {
			m.custom_id = a.custom_id
			m.title = a.title
		}
	}
	if m.custom_id == '' || m.title == '' {
		panic('veyfert: ${T.name} needs @[veyfert.Modal(custom_id: ..., title: ...)]')
	}
	$for field in T.fields {
		mut input := ModalInput{
			name:     field.name
			required: !field.is_option
		}
		mut is_input := false
		$for a in field.attributes {
			$if a is Label {
				is_input = true
				input.label = a.text
			} $else $if a is Desc {
				input.description = a.text
			} $else $if a is Placeholder {
				input.placeholder = a.text
			} $else $if a is Paragraph {
				input.style = .paragraph
			} $else $if a is MinLength {
				input.min_length = a.value
			} $else $if a is MaxLength {
				input.max_length = a.value
			} $else $if a is Min {
				input.min = a.value
			} $else $if a is Max {
				input.max = a.value
			} $else $if a is Radio {
				input.radio = true
			} $else $if a is Checkboxes {
				input.checkboxes = true
			} $else $if a is Channels {
				input.channel_types = parse_channel_types(a.types)
			} $else $if a is FileTypes {
				input.file_types = parse_file_types(a.types)
			}
		}
		// The generic calls stay out of `$if a is Label`, where V 0.5.3 makes them for the type of
		// every field (vlang/v#32876).
		$if field.is_array {
			if is_input {
				$if field.is_option {
					m.components << input.list_opt(form.$(field.name))
				} $else {
					m.components << input.list(form.$(field.name))
				}
			}
		} $else $if field.is_enum || field.typ is string || field.typ is bool || field.typ is discord.Color || field.typ is discord.User || field.typ is discord.Member || field.typ is discord.Role || field.typ is discord.Channel || field.typ is discord.Mentionable || field.typ is discord.Attachment || field.typ is ?string || field.typ is ?discord.Color || field.typ is ?discord.User || field.typ is ?discord.Member || field.typ is ?discord.Role || field.typ is ?discord.Channel || field.typ is ?discord.Mentionable || field.typ is ?discord.Attachment {
			if is_input {
				$if field.is_option {
					m.components << input.one_opt(form.$(field.name))
				} $else {
					m.components << input.one(form.$(field.name))
				}
			}
		} $else {
			$for a in field.attributes {
				$if a is Label {
					$compile_error('veyfert: unsupported modal field type; use string, bool, an enum, discord.Color, User, Member, Role, Channel, Mentionable or Attachment, their ?T forms, or lists of them')
				}
			}
		}
	}
	if m.components.len == 0 || m.components.len > 5 {
		panic('veyfert: the modal ${T.name} has ${m.components.len} inputs; Discord allows 1 to 5')
	}
	return m
}

// one, one_opt, list and list_opt build the input of a field, prefilled with its value. An enum
// that is not optional always has a value, so it counts as none.

fn (f ModalInput) one[E](value E) discord.Component {
	$if E is $enum {
		return f.labelled([]E{}, false)
	} $else {
		return f.labelled([value], false)
	}
}

fn (f ModalInput) one_opt[E](value ?E) discord.Component {
	mut given := []E{}
	if v := value {
		given << v
	}
	return f.labelled(given, false)
}

fn (f ModalInput) list[E](value []E) discord.Component {
	return f.labelled(value, true)
}

fn (f ModalInput) list_opt[E](value ?[]E) discord.Component {
	return f.labelled(value or { []E{} }, true)
}

// labelled builds the input for a type, with `given` already picked or written.
fn (f ModalInput) labelled[E](given []E, list bool) discord.Component {
	mut input := discord.Component{}
	$if E is $enum {
		mut picked := []string{}
		for value in given {
			picked << '${value}' // `given.map(it.str())` has no type here for V
		}
		input = f.choices(choices_of[E](), picked, list)
	} $else $if E is string {
		if list {
			f.unsupported('[]string')
		}
		text := if given.len > 0 { given[0] } else { '' }
		input = discord.text_input(
			custom_id:   f.name
			style:       f.style
			placeholder: f.placeholder
			value:       if text != '' { text } else { none }
			required:    f.required
			min_length:  f.min_length
			max_length:  f.max_length
		)
	} $else $if E is bool {
		if list {
			f.unsupported('[]bool')
		}
		input = discord.checkbox(f.name, given.len > 0 && given[0])
	} $else $if E is discord.Color {
		if list {
			f.unsupported('[]discord.Color')
		}
		// A color that is not optional starts unset: 0 is black.
		mut color := ?int(none)
		if given.len > 0 && (given[0].value != 0 || !f.required) {
			color = given[0].value
		}
		input = discord.color_picker(f.name, required: f.required, default: color)
	} $else $if E is discord.Attachment {
		input = discord.file_upload(f.name,
			required:   f.required
			min_values: f.min
			max_values: f.most(list, 10)
			file_types: f.file_types
		)
	} $else $if E is discord.User {
		input = f.select_of(.user_select, given.map(preset(it.id, 'user')), list)
	} $else $if E is discord.Member {
		input = f.select_of(.user_select, given.map(preset((it.user or { discord.User{} }).id, 'user')),
			list)
	} $else $if E is discord.Role {
		input = f.select_of(.role_select, given.map(preset(it.id, 'role')), list)
	} $else $if E is discord.Channel {
		input = f.select_of(.channel_select, given.map(preset(it.id, 'channel')), list)
	} $else $if E is discord.Mentionable {
		input = f.select_of(.mentionable_select, given.map(preset(it.id, if it.role != none {
			'role'
		} else {
			'user'
		})), list)
	} $else {
		f.unsupported('[]${E.name}')
	}
	return discord.label(f.label, input, f.description)
}

@[noreturn]
fn (f ModalInput) unsupported(typ string) {
	panic('veyfert: the modal field `${f.name}` is a ${typ}; lists can be of an enum, discord.User, Member, Role, Channel, Mentionable or Attachment')
}

// most is how many values a list takes: its @[Max], or all that Discord allows.
fn (f ModalInput) most(list bool, limit int) ?int {
	if !list {
		return none
	}
	return f.max or { limit }
}

fn preset(id discord.Snowflake, kind string) discord.DefaultValue {
	return discord.DefaultValue{
		id:   id
		kind: kind
	}
}

fn (f ModalInput) select_of(kind discord.ComponentType, presets []discord.DefaultValue, list bool) discord.Component {
	opts := discord.SelectMenuOptions{
		custom_id:      f.name
		placeholder:    f.placeholder
		required:       f.required
		min_values:     if list { f.min } else { none }
		max_values:     f.most(list, 25)
		default_values: presets.filter(!it.id.is_zero())
		channel_types:  f.channel_types
	}
	return match kind {
		.role_select { discord.role_select(opts) }
		.channel_select { discord.channel_select(opts) }
		.mentionable_select { discord.mentionable_select(opts) }
		else { discord.user_select(opts) }
	}
}

fn (f ModalInput) choices(all []ChoiceJson, picked []string, list bool) discord.Component {
	options := all.map(discord.SelectOption{
		label:   it.name
		value:   it.value
		default: if it.value in picked { true } else { none }
	})
	if f.radio {
		if list {
			panic('veyfert: the modal field `${f.name}` is a list; use @[veyfert.Checkboxes], not Radio')
		}
		f.check_count(options.len, 2, 10, 'a radio group')
		return discord.radio_group(f.name, options, required: f.required)
	}
	if f.checkboxes {
		if !list {
			panic('veyfert: the modal field `${f.name}` takes one value; use @[veyfert.Radio], not Checkboxes')
		}
		f.check_count(options.len, 1, 10, 'a checkbox group')
		return discord.checkbox_group(f.name, options,
			required:   f.required
			min_values: f.min
			max_values: f.max
		)
	}
	f.check_count(options.len, 1, 25, 'a select')
	return discord.string_select(
		custom_id:   f.name
		placeholder: f.placeholder
		required:    f.required
		min_values:  if list { f.min } else { none }
		max_values:  f.most(list, options.len)
		options:     options
	)
}

fn (f ModalInput) check_count(n int, min int, max int, what string) {
	if n < min || n > max {
		panic('veyfert: the modal field `${f.name}` has ${n} values; ${what} takes ${min} to ${max}')
	}
}

// fill_modal copies what a user sent into the fields of `form`.
fn fill_modal[T](mut form T, values map[string][]string, resolved discord.Resolved) ! {
	$for field in T.fields {
		mut is_input := false
		$for a in field.attributes {
			$if a is Label {
				is_input = true
			}
		}
		given := values[field.name] or { []string{} }
		$if field.is_array {
			if is_input {
				$if field.is_option {
					if given.len > 0 {
						form.$(field.name) = read_list_opt(form.$(field.name), given, resolved)!
					} else {
						form.$(field.name) = none
					}
				} $else {
					form.$(field.name) = read_list(form.$(field.name), given, resolved)!
				}
			}
		} $else $if field.is_enum {
			if is_input {
				if given.len > 0 && given[0] != '' {
					$if field.is_option {
						form.$(field.name) = parse_enum_opt(form.$(field.name), given[0])!
					} $else {
						form.$(field.name) = int(parse_enum(form.$(field.name), given[0])!)
					}
				} else {
					$if field.is_option {
						form.$(field.name) = none
					} $else {
						return error('`${field.name}` is missing')
					}
				}
			}
		} $else $if field.typ is string {
			if is_input {
				form.$(field.name) = if given.len > 0 { given[0] } else { '' }
			}
		} $else $if field.typ is bool {
			if is_input {
				form.$(field.name) = given.len > 0 && given[0] == 'true'
			}
		} $else $if field.typ is discord.Color || field.typ is discord.User || field.typ is discord.Member || field.typ is discord.Role || field.typ is discord.Channel || field.typ is discord.Mentionable || field.typ is discord.Attachment {
			if is_input {
				got := read_list([form.$(field.name)], given, resolved)!
				if got.len == 0 {
					return error('`${field.name}` is missing')
				}
				form.$(field.name) = got[0]
			}
		} $else $if field.typ is ?string {
			if is_input {
				if given.len > 0 && given[0] != '' {
					form.$(field.name) = given[0]
				} else {
					form.$(field.name) = none
				}
			}
		} $else $if field.typ is ?discord.Color || field.typ is ?discord.User || field.typ is ?discord.Member || field.typ is ?discord.Role || field.typ is ?discord.Channel || field.typ is ?discord.Mentionable || field.typ is ?discord.Attachment {
			if is_input {
				got := read_one_opt(form.$(field.name), given, resolved)!
				if got.len > 0 {
					form.$(field.name) = got[0]
				} else {
					form.$(field.name) = none
				}
			}
		}
	}
}

// The read helpers take the field's value so its type can be passed without naming it.

fn read_one_opt[E](_ ?E, given []string, resolved discord.Resolved) ![]E {
	return read_values[E](given, resolved)!
}

fn read_list[E](_ []E, given []string, resolved discord.Resolved) ![]E {
	return read_values[E](given, resolved)!
}

fn read_list_opt[E](_ ?[]E, given []string, resolved discord.Resolved) ![]E {
	return read_values[E](given, resolved)!
}

// read_values turns the values of an input into E: IDs become what Discord resolved for them.
@[markused]
fn read_values[E](given []string, resolved discord.Resolved) ![]E {
	mut out := []E{cap: given.len}
	for text in given {
		$if E is $enum {
			out << parse_enum(unsafe { E(0) }, text)!
		} $else $if E is discord.Color {
			out << discord.Color{text.int()}
		} $else $if E is discord.User {
			out << resolved_user(resolved, text)!
		} $else $if E is discord.Member {
			out << resolved_member(resolved, text)!
		} $else $if E is discord.Mentionable {
			out << resolved_mentionable(resolved, text)!
		} $else $if E is discord.Role {
			out << resolved.roles[text] or { return error('the role is missing from the interaction') }
		} $else $if E is discord.Channel {
			out << resolved.channels[text] or {
				return error('the channel is missing from the interaction')
			}
		} $else $if E is discord.Attachment {
			out << resolved.attachments[text] or {
				return error('the attachment is missing from the interaction')
			}
		}
	}
	return out
}

// modal_values reads a modal submission: custom_id to the values sent, as text. An input left
// empty has none. Inputs come inside labels or, in older modals, inside action rows.
fn modal_values(components discord.RawJson) map[string][]string {
	mut out := map[string][]string{}
	if components.text != '' {
		tree := json2.decode[json2.Any](components.text) or { return out }
		collect_values(tree, mut out)
	}
	return out
}

fn collect_values(node json2.Any, mut out map[string][]string) {
	match node {
		[]json2.Any {
			for child in node {
				collect_values(child, mut out)
			}
		}
		map[string]json2.Any {
			if id := node['custom_id'] {
				if value := node['value'] {
					if value !is json2.Null {
						// A color comes as a number, which json2 reads as f64.
						out[id.str()] = [
							if value is f64 { i64(value).str() } else { value.str() },
						]
					}
				} else if values := node['values'] {
					out[id.str()] = values.as_array().map(it.str())
				}
			}
			if child := node['component'] {
				collect_values(child, mut out)
			}
			if children := node['components'] {
				collect_values(children, mut out)
			}
		}
		else {}
	}
}
