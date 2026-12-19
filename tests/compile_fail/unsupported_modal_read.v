// expect: veyfert: read gives string, bool, an enum
module main

import veyfert

@[veyfert.CustomId('age')]
struct AgeForm {}

fn (f AgeForm) submit(mut ctx veyfert.ModalContext) ! {
	println(ctx.read[int]('age')!)
}

fn main() {
	mut bot := veyfert.new_client(token: 'x')
	bot.modals.add(AgeForm{})
}
