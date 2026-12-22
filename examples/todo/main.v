module main

import json2
import os
import sync
import veyfert
import veyfert.discord

// A to-do list for each person: /todo shows yours, only to you. Buttons add tasks and clear the ones
// that are done, and a menu checks them. The lists are kept in a JSON file.
//
// Run it from the folder that contains veyfert:
//   DISCORD_TOKEN=... GUILD_ID=... v -path "@vlib|@vmodules|$PWD" run veyfert/examples/todo
// TODO_FILE chooses the file (todo.json by default).

const max_tasks = 25 // the options that fit in a menu

struct Task {
	text string
mut:
	done bool
}

// Lists holds the tasks of every user. Handlers run on several threads, so a mutex guards it, and
// every change is written to the file while it is held.
@[heap]
struct Lists {
	path string
mut:
	mu    &sync.Mutex = sync.new_mutex()
	tasks map[string][]Task // by user ID
}

fn load_lists(path string) !&Lists {
	mut lists := &Lists{
		path: path
	}
	if os.exists(path) {
		lists.tasks = json2.decode[map[string][]Task](os.read_file(path)!)!
	}
	return lists
}

fn (mut l Lists) of(user_id discord.Snowflake) []Task {
	l.mu.lock()
	defer {
		l.mu.unlock()
	}
	return (l.tasks[user_id.str()] or { []Task{} }).clone()
}

// change replaces the tasks of a user with what `edit` makes of them, and returns them.
fn (mut l Lists) change(user_id discord.Snowflake, edit fn (tasks []Task) ![]Task) ![]Task {
	l.mu.lock()
	defer {
		l.mu.unlock()
	}
	tasks := edit((l.tasks[user_id.str()] or { []Task{} }).clone())!
	l.tasks[user_id.str()] = tasks
	os.write_file('${l.path}.tmp', json2.encode(l.tasks))!
	os.mv('${l.path}.tmp', l.path)!
	return tasks.clone()
}

// panel is the message with the list, its menu and its buttons.
fn panel(tasks []Task) veyfert.MessageOptions {
	mut lines := []string{}
	mut options := []discord.SelectOption{}
	for i, task in tasks {
		lines << if task.done { '✅ ~~${task.text}~~' } else { '⬜ ${task.text}' }
		options << discord.SelectOption{
			label:   task.text
			value:   i.str()
			default: task.done // the menu opens with the done ones checked
		}
	}
	done := tasks.filter(it.done).len
	mut rows := []discord.Component{}
	if tasks.len > 0 {
		rows << discord.action_row(discord.string_select(
			custom_id:   'todo:check'
			placeholder: 'Check what you have done'
			min_values:  0
			max_values:  tasks.len
			options:     options
		))
	}
	rows << discord.action_row(discord.button(
		style:     .primary
		label:     'Add'
		custom_id: 'todo:add'
		disabled:  tasks.len >= max_tasks
	), discord.button(
		style:     .secondary
		label:     'Clear done'
		custom_id: 'todo:clear'
		disabled:  done == 0
	))
	return veyfert.MessageOptions{
		embeds:     [
			discord.Embed{
				title:       'To do: ${done} of ${tasks.len} done'
				description: if lines.len > 0 {
					lines.join('\n')
				} else {
					'Nothing yet. Press **Add**.'
				}
				color:       if tasks.len > 0 && done == tasks.len {
					discord.colors.green
				} else {
					discord.colors.blurple
				}
			},
		]
		components: rows
		ephemeral:  true
	}
}

@[veyfert.Declare(name: 'todo', description: 'Shows your to-do list')]
struct ShowTodo {
	lists &Lists
}

fn (s ShowTodo) run(mut ctx veyfert.CommandContext) ! {
	mut lists := s.lists
	ctx.write(panel(lists.of(ctx.author().id)))!
}

@[veyfert.CustomId('todo:add')]
struct AddButton {
	lists &Lists
}

fn (a AddButton) run(mut ctx veyfert.ComponentContext) ! {
	ctx.modal(NewTasks{
		lists: a.lists
	})!
}

@[veyfert.Modal(custom_id: 'todo:new', title: 'What do you have to do?')]
struct NewTasks {
	lists &Lists
mut:
	tasks string @[veyfert.Label: 'One task per line'; veyfert.MaxLength: 1000; veyfert.Paragraph; veyfert.Placeholder: 'Water the plants']
}

fn (n NewTasks) submit(mut ctx veyfert.ModalContext) ! {
	// A menu's option holds 100 characters.
	added := n.tasks.split_into_lines().map(it.trim_space()).filter(it != '').map(Task{
		text: it.runes()#[..100].string()
	})
	mut lists := n.lists
	tasks := lists.change(ctx.author().id, fn [added] (tasks []Task) ![]Task {
		mut all := tasks.clone()
		all << added
		if all.len > max_tasks {
			return error('A list holds ${max_tasks} tasks. Clear the ones you have done first.')
		}
		return all
	}) or {
		ctx.write(content: err.msg(), ephemeral: true)!
		return
	}
	ctx.update(panel(tasks))!
}

// CheckTasks gets every task that is checked in the menu, so the others are not done.
@[veyfert.CustomId('todo:check')]
struct CheckTasks {
	lists &Lists
}

fn (c CheckTasks) run(mut ctx veyfert.ComponentContext) ! {
	checked := ctx.values.clone()
	mut lists := c.lists
	tasks := lists.change(ctx.author().id, fn [checked] (tasks []Task) ![]Task {
		mut all := tasks.clone()
		for i, mut task in all {
			task.done = i.str() in checked
		}
		return all
	})!
	ctx.update(panel(tasks))!
}

@[veyfert.CustomId('todo:clear')]
struct ClearDone {
	lists &Lists
}

fn (c ClearDone) run(mut ctx veyfert.ComponentContext) ! {
	mut lists := c.lists
	tasks := lists.change(ctx.author().id, fn (tasks []Task) ![]Task {
		return tasks.filter(!it.done)
	})!
	ctx.update(panel(tasks))!
}

fn main() {
	path := os.getenv_opt('TODO_FILE') or { 'todo.json' }
	lists := load_lists(path) or { panic('cannot read ${path}: ${err}') }
	mut bot := veyfert.new_client(token: os.getenv('DISCORD_TOKEN'))
	add_todo(mut bot, lists)
	guild_id := os.getenv('GUILD_ID')
	bot.upload_commands(
		guild_id:   if guild_id != '' { discord.Snowflake.parse(guild_id)! } else { none }
		cache_path: '.veyfert/todo.json'
	)!
	bot.run()!
}

fn add_todo(mut bot veyfert.Client, lists &Lists) {
	bot.commands.add(ShowTodo{
		lists: lists
	})
	bot.components.add(AddButton{
		lists: lists
	})
	bot.components.add(CheckTasks{
		lists: lists
	})
	bot.components.add(ClearDone{
		lists: lists
	})
	bot.modals.add(NewTasks{
		lists: lists
	})
}
