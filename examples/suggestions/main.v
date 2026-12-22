module main

import json2
import os
import sync
import veyfert
import veyfert.discord
import veyfert.formatter

// A suggestion box: /suggest opens a form, and the suggestion is posted with buttons to vote and a
// thread to discuss it. The staff approve or deny it, with a reason if they want, which closes the
// vote. The suggestions are kept in a JSON file, so the buttons still work after a restart.
//
// Run it from the folder that contains veyfert:
//   DISCORD_TOKEN=... GUILD_ID=... v -path "@vlib|@vmodules|$PWD" run veyfert/examples/suggestions
//
// Optional settings:
//   SUGGESTIONS_CHANNEL_ID  where suggestions go; by default, the channel where /suggest is used
//   STAFF_ROLE_ID           a role that may approve and deny, besides members who manage the server
//   SUGGESTIONS_FILE        the file (suggestions.json by default)
// The bot needs Send Messages, Embed Links and Create Public Threads in that channel.

const suggestions_channel_id = env_id('SUGGESTIONS_CHANNEL_ID')
const staff_role_id = env_id('STAFF_ROLE_ID')

fn env_id(name string) discord.Snowflake {
	return discord.Snowflake.parse(os.getenv(name)) or { discord.Snowflake{} }
}

enum Stage {
	open
	approved
	denied
}

struct Suggestion {
	author_id discord.Snowflake
	title     string
	details   string
mut:
	votes  map[string]bool // by user ID: true in favor, false against
	status Stage
	staff  string // who closed it
	reason string
}

// Box holds the suggestions by the ID of their message. Handlers run on several threads, so a mutex
// guards it, and every change is written to the file while it is held.
@[heap]
struct Box {
	path string
mut:
	mu   &sync.Mutex = sync.new_mutex()
	list map[string]Suggestion
}

fn load_box(path string) !&Box {
	mut box := &Box{
		path: path
	}
	if os.exists(path) {
		box.list = json2.decode[map[string]Suggestion](os.read_file(path)!)!
	}
	return box
}

fn (mut b Box) add(message_id discord.Snowflake, s Suggestion) ! {
	b.mu.lock()
	defer {
		b.mu.unlock()
	}
	b.list[message_id.str()] = s
	b.save()!
}

// change applies `edit` to an open suggestion and returns the result.
fn (mut b Box) change(message_id discord.Snowflake, edit fn (mut s Suggestion)) !Suggestion {
	b.mu.lock()
	defer {
		b.mu.unlock()
	}
	mut s := b.list[message_id.str()] or { return error('I do not know this suggestion.') }
	if s.status != .open {
		return error('This suggestion is closed.')
	}
	edit(mut s)
	b.list[message_id.str()] = s
	b.save()!
	return s
}

// save writes a temporary file first, so that a crash never leaves half of it. The caller holds the
// mutex.
fn (b &Box) save() ! {
	os.write_file('${b.path}.tmp', json2.encode(b.list))!
	os.mv('${b.path}.tmp', b.path)!
}

// post is the message of a suggestion, with its votes so far. Once closed it has no buttons.
fn post(s Suggestion) veyfert.MessageOptions {
	in_favor := s.votes.values().filter(it).len
	against := s.votes.len - in_favor
	color, title := match s.status {
		.open { discord.colors.blurple, s.title }
		.approved { discord.colors.green, '✅ ${s.title}' }
		.denied { discord.colors.red, '❌ ${s.title}' }
	}
	mut fields := [
		discord.EmbedField{
			name:  'Votes'
			value: '👍 ${in_favor}  👎 ${against}'
		},
	]
	if s.status != .open {
		fields << discord.EmbedField{
			name:  if s.status == .approved { 'Approved' } else { 'Denied' }
			value: if s.reason != '' { 'By ${s.staff}: ${s.reason}' } else { 'By ${s.staff}' }
		}
	}
	return veyfert.MessageOptions{
		embeds:     [
			discord.Embed{
				title:       title
				description: '${s.details}\n\nSuggested by ${formatter.user_mention(s.author_id)}'
				color:       color
				fields:      fields
			},
		]
		components: if s.status == .open {
			[
				discord.action_row(discord.button(
					style:     .secondary
					emoji:     discord.parse_emoji('👍')
					label:     in_favor.str()
					custom_id: 'suggestion:vote:up'
				), discord.button(
					style:     .secondary
					emoji:     discord.parse_emoji('👎')
					label:     against.str()
					custom_id: 'suggestion:vote:down'
				), discord.button(
					style:     .success
					label:     'Approve'
					custom_id: 'suggestion:close:approved'
				), discord.button(
					style:     .danger
					label:     'Deny'
					custom_id: 'suggestion:close:denied'
				)),
			]
		} else {
			[]
		}
	}
}

@[veyfert.Contexts('guild')]
@[veyfert.Declare(name: 'suggest', description: 'Suggests something for the server')]
struct Suggest {
	box &Box
}

fn (s Suggest) run(mut ctx veyfert.CommandContext) ! {
	ctx.modal(SuggestionForm{
		box: s.box
	})!
}

@[veyfert.Modal(custom_id: 'suggestion:new', title: 'New suggestion')]
struct SuggestionForm {
	box &Box
mut:
	subject string @[veyfert.Label: 'Your suggestion'; veyfert.MaxLength: 90; veyfert.Placeholder: 'A channel for pets']
	details string @[veyfert.Label: 'Why is it a good idea?'; veyfert.MaxLength: 1500; veyfert.Paragraph]
}

fn (f SuggestionForm) submit(mut ctx veyfert.ModalContext) ! {
	channel_id := if suggestions_channel_id.is_zero() {
		ctx.channel_id() or { return }
	} else {
		suggestions_channel_id
	}
	// Posting and opening the thread are two requests: defer, so that they may take over 3 seconds.
	ctx.defer_reply(true)!
	s := Suggestion{
		author_id: ctx.author().id
		title:     f.subject
		details:   f.details
	}
	message := ctx.client.messages.write(channel_id, post(s))!
	mut box := f.box
	box.add(message.id, s)!
	ctx.client.threads.create_from_message(channel_id, message.id, f.subject,
		auto_archive_duration: .one_week
	) or { ctx.client.logger.warn('the suggestion has no thread: ${err}') }
	ctx.edit_response(
		content: 'Posted: ${formatter.message_link(ctx.guild_id(), channel_id, message.id)}'
	)!
}

// CastVote counts a vote for or against; pressing the same button again takes it back.
@[veyfert.CustomIdPrefix('suggestion:vote:')]
struct CastVote {
	box &Box
}

fn (v CastVote) run(mut ctx veyfert.ComponentContext) ! {
	message := ctx.interaction.message or { return }
	user_id := ctx.author().id.str()
	in_favor := ctx.custom_id.ends_with(':up')
	mut box := v.box
	s := box.change(message.id, fn [user_id, in_favor] (mut s Suggestion) {
		if before := s.votes[user_id] {
			if before == in_favor {
				s.votes.delete(user_id)
				return
			}
		}
		s.votes[user_id] = in_favor
	}) or {
		ctx.write(content: err.msg(), ephemeral: true)!
		return
	}
	ctx.update(post(s))!
}

// Staff lets through members who manage the server and the staff role.
struct Staff {}

fn (mut g Staff) check_handler(mut ctx veyfert.InteractionContext) ! {
	member := ctx.member() or { return veyfert.deny('Suggestions live in servers.') }
	perms := discord.Permissions.parse(member.permissions or { '0' })
	if perms.has(.manage_guild) || perms.has(.administrator) || staff_role_id in member.roles {
		return
	}
	return veyfert.deny('Only the staff can approve or deny suggestions.')
}

// Close asks for the reason; the form it opens says in its ID whether it approves or denies.
@[veyfert.CustomIdPrefix('suggestion:close:')]
struct Close {
	box &Box
mut:
	guard Staff // a field whose type has check_handler runs before `run`
}

fn (c Close) run(mut ctx veyfert.ComponentContext) ! {
	verdict := ctx.custom_id.all_after_last(':')
	ctx.modal(Verdict{
		box: c.box
	},
		custom_id: 'suggestion:verdict:${verdict}'
		texts:     {
			'reason': 'The suggestion will be **${verdict}**, and nobody will be able to vote.'
		}
	)!
}

@[veyfert.CustomIdRegex('^suggestion:verdict:')]
@[veyfert.Modal(custom_id: 'suggestion:verdict', title: 'Close the suggestion')]
struct Verdict {
	box &Box
mut:
	reason ?string @[veyfert.Label: 'Reason'; veyfert.MaxLength: 500; veyfert.Paragraph]
}

fn (f Verdict) submit(mut ctx veyfert.ModalContext) ! {
	message := ctx.interaction.message or { return }
	status := if ctx.custom_id.ends_with(':approved') { Stage.approved } else { Stage.denied }
	staff := ctx.author().mention()
	reason := f.reason or { '' }
	mut box := f.box
	s := box.change(message.id, fn [status, staff, reason] (mut s Suggestion) {
		s.status = status
		s.staff = staff
		s.reason = reason
	}) or {
		ctx.write(content: err.msg(), ephemeral: true)!
		return
	}
	ctx.update(post(s))!
}

fn main() {
	path := os.getenv_opt('SUGGESTIONS_FILE') or { 'suggestions.json' }
	box := load_box(path) or { panic('cannot read ${path}: ${err}') }
	mut bot := veyfert.new_client(token: os.getenv('DISCORD_TOKEN'))
	add_handlers(mut bot, box)
	guild_id := os.getenv('GUILD_ID')
	bot.upload_commands(
		guild_id:   if guild_id != '' { discord.Snowflake.parse(guild_id)! } else { none }
		cache_path: '.veyfert/suggestions.json'
	)!
	bot.run()!
}

fn add_handlers(mut bot veyfert.Client, box &Box) {
	bot.commands.add(Suggest{
		box: box
	})
	bot.components.add(CastVote{
		box: box
	})
	bot.components.add(Close{
		box: box
	})
	bot.modals.add(SuggestionForm{
		box: box
	})
	bot.modals.add(Verdict{
		box: box
	})
}
