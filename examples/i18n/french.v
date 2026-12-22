module main

import veyfert

const french = Texts{
	coin:       veyfert.CommandText{
		name:        'pièce'
		description: 'Devine comment tombe une pièce'
		options:     {
			'side': veyfert.CommandText{
				name:        'côté'
				description: 'Pile ou face'
				choices:     {
					'heads': 'Face'
					'tails': 'Pile'
				}
			}
		}
	}
	wave:       veyfert.CommandText{
		name:        'saluer'
		description: "Fait signe à quelqu'un"
		options:     {
			'user': veyfert.CommandText{
				name:        'membre'
				description: 'À qui'
			}
		}
	}
	won:        'Bien deviné !'
	lost:       'Pas de chance cette fois.'
	heads:      'Face'
	tails:      'Pile'
	streak:     fn (wins int) string {
		return if wins == 1 {
			'Cela fait 1 victoire.'
		} else {
			'Cela fait ${wins} victoires de suite.'
		}
	}
	waves:      fn (from string, to string) string {
		return '${from} fait signe à ${to} !'
	}
	wait:       fn (seconds string) string {
		return 'Doucement : réessaie dans ${seconds} s.'
	}
	went_wrong: "Quelque chose s'est mal passé."
}
