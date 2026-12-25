module main

// Registers and uses, one case a run, structs that share their name with a type of veyfert or of V's
// library. ../name_clash_test.v builds it and runs every case.
import os
import time
import veyfert
import veyfert.discord
import veyfert.testing

@[veyfert.Declare(name: 'config', description: 'Named like a type of V')]
struct Config {}

fn (c Config) run(mut ctx veyfert.CommandContext) ! {
	ctx.write(content: 'it ran')!
}

@[veyfert.Declare(name: 'cooldown', description: 'Named like a type of the module veyfert')]
struct Cooldown {}

fn (c Cooldown) run(mut ctx veyfert.CommandContext) ! {
	ctx.write(content: 'it ran')!
}

@[veyfert.CustomId('poll')]
struct Poll {}

fn (p Poll) run(mut ctx veyfert.ComponentContext) ! {
	ctx.write(content: 'it ran')!
}

@[veyfert.Modal(custom_id: 'role', title: 'Role')]
struct Role {
	name string @[veyfert.Label: 'Name']
}

fn (r Role) submit(mut ctx veyfert.ModalContext) ! {
	ctx.write(content: 'it ran')!
}

@[discord.Event('BAN')]
struct Ban {
	n int
}

fn ran(_ Ban, mut _ veyfert.Client) ! {
	println('it ran')
}

fn every(_ Ban) bool {
	return true
}

fn main() {
	mut bot := testing.client(none, testing.new_transport())
	match os.args[1] {
		'command' {
			bot.commands.add(Config{})
			println(bot.handle_http(testing.command_interaction('config', '[]'), time.second).body)
		}
		'own' {
			bot.commands.add(Cooldown{})
			println(bot.handle_http(testing.command_interaction('cooldown', '[]'), time.second).body)
		}
		'component' {
			bot.components.add(Poll{})
			println(bot.handle_http(testing.component_interaction('poll', []), time.second).body)
		}
		'modal' {
			bot.modals.add(Role{})
			println(bot.handle_http(testing.modal_submit('role', {
				'name': 'mods'
			}), time.second).body)
		}
		else {
			event(os.args[1])!
		}
	}
}

fn event(case string) ! {
	mut gateway := testing.start_gateway(31985, ['30'])!
	mut bot := testing.client(gateway, testing.new_transport())
	if case == 'on' {
		bot.on[Ban](ran)
	}
	spawn fn [mut bot] () {
		bot.run() or {}
	}()
	gateway.wait_identified(5 * time.second)
	spawn fn [mut bot] () {
		time.sleep(200 * time.millisecond)
		bot.emit(Ban{ n: 1 })
	}()
	match case {
		'once' {
			bot.once[Ban](ran)
		}
		'wait_for' {
			bot.wait_for[Ban](every, 5 * time.second) or { return }
			println('it ran')
		}
		'collect' {
			bot.collect[Ban](every, ran, timeout: 5 * time.second, max: 1)
		}
		else {}
	}
	time.sleep(500 * time.millisecond)
}
