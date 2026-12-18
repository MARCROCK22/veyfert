// expect: veyfert: unsupported modal field type
module main

import veyfert

@[veyfert.Modal(custom_id: 'age', title: 'Your age')]
struct AgeForm {
mut:
	age int @[veyfert.Label: 'Age']
}

fn (f AgeForm) submit(mut ctx veyfert.ModalContext) ! {}

fn main() {
	mut bot := veyfert.new_client(token: 'x')
	bot.modals.add(AgeForm{})
}
