module main

import veyfert

const english = Texts{
	coin:       veyfert.CommandText{
		description: 'Guess how a coin lands'
	}
	wave:       veyfert.CommandText{
		description: 'Waves at someone'
	}
	won:        'You guessed it!'
	lost:       'Better luck next time.'
	heads:      'Heads'
	tails:      'Tails'
	streak:     fn (wins int) string {
		return if wins == 1 { 'That is 1 win.' } else { 'That is ${wins} wins in a row.' }
	}
	waves:      fn (from string, to string) string {
		return '${from} waves at ${to}!'
	}
	wait:       fn (seconds string) string {
		return 'Slow down: try again in ${seconds} s.'
	}
	went_wrong: 'Something went wrong.'
}
