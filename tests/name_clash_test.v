module main

import os

// V 0.5.3 mixes up a struct of the bot with another type of the same name (vlang/v#34962). Registering one
// has to work, as with V's master, or say which name to change. What it must not do is to end the bot
// later, when a user runs the command.
fn test_a_clashing_name_works_or_is_reported_when_it_is_registered() {
	root := @VMODROOT
	mut exe := os.join_path(os.temp_dir(), 'veyfert_name_clash')
	$if windows {
		exe += '.exe'
	}
	// -nocache, or V's master goes over its limit on generic instances (vlang/v#36519).
	built := os.exec([@VEXE, '-nocache', '-path', '@vlib|@vmodules|${os.dir(root)}', '-o', exe,
		os.join_path(root, 'tests', 'name_clash')])
	assert built.exit_code == 0, built.output
	defer {
		os.rm(exe) or {}
	}
	for case, name in {
		'command':   'ConfigCommand'
		'own':       'CooldownCommand'
		'component': 'PollHandler'
		'modal':     'RoleModal'
		'on':        'BanEvent'
		'once':      'BanEvent'
		'wait_for':  'BanEvent'
		'collect':   'BanEvent'
	} {
		res := os.exec([exe, case])
		assert res.output.contains('it ran') || res.output.contains('for example to `${name}`'), '${case}: ${res.output}'
	}
}
