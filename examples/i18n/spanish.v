module main

import veyfert

const spanish = Texts{
	coin:       veyfert.CommandText{
		name:        'moneda'
		description: 'Adivina cómo cae una moneda'
		options:     {
			'side': veyfert.CommandText{
				name:        'lado'
				description: 'Cara o cruz'
				choices:     {
					'heads': 'Cara'
					'tails': 'Cruz'
				}
			}
		}
	}
	wave:       veyfert.CommandText{
		name:        'saludar'
		description: 'Saluda a alguien con la mano'
		options:     {
			'user': veyfert.CommandText{
				name:        'usuario'
				description: 'A quién'
			}
		}
	}
	won:        '¡Has acertado!'
	lost:       'Más suerte la próxima vez.'
	heads:      'Cara'
	tails:      'Cruz'
	streak:     fn (wins int) string {
		return if wins == 1 { 'Llevas 1 victoria.' } else { 'Llevas ${wins} victorias seguidas.' }
	}
	waves:      fn (from string, to string) string {
		return '¡${from} saluda a ${to}!'
	}
	wait:       fn (seconds string) string {
		return 'Más despacio: inténtalo de nuevo en ${seconds} s.'
	}
	went_wrong: 'Algo ha salido mal.'
}
