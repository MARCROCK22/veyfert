module main

import crypto.rand
import os
import time
import veyfert
import veyfert.discord
import veyfert.formatter

// A trivia game. /trivia asks questions with four buttons that anyone in the channel can press,
// once per question; when the time is up it shows who was right, the fastest first, and at the
// end the scores.
//
// Run it from the folder that contains veyfert:
//   DISCORD_TOKEN=... GUILD_ID=... v -path "@vlib|@vmodules|$PWD" run veyfert/examples/trivia
// Setting: TRIVIA_SECONDS, how long each question waits for answers (20 by default).

const time_to_answer = (os.getenv_opt('TRIVIA_SECONDS') or { '20' }).i64() * time.second
const pause = 4 * time.second // to read the answer before the next question

struct Question {
	text  string
	right string
	wrong []string // three
}

const questions = [
	Question{'What is the largest planet of the solar system?', 'Jupiter', ['Saturn', 'Neptune',
		'Earth']},
	Question{'How many bones does an adult human have?', '206', ['186', '226', '306']},
	Question{'Which metal is liquid at room temperature?', 'Mercury', ['Lead', 'Tin', 'Gallium']},
	Question{'In which year did humans first walk on the Moon?', '1969', ['1959', '1965', '1972']},
	Question{'What is the capital of Australia?', 'Canberra', ['Sydney', 'Melbourne', 'Perth']},
	Question{'Who painted The Starry Night?', 'Vincent van Gogh', ['Claude Monet', 'Pablo Picasso',
		'Paul Cézanne']},
	Question{'Which is the longest river of South America?', 'Amazon', ['Paraná', 'Orinoco',
		'Magdalena']},
	Question{'How many squares does a chessboard have?', '64', ['32', '81', '100']},
	Question{'Which gas do plants take from the air to grow?', 'Carbon dioxide', ['Oxygen', 'Nitrogen',
		'Hydrogen']},
	Question{'What does the C in CPU stand for?', 'Central', ['Computer', 'Core', 'Control']},
	Question{'Which animal is the fastest on land?', 'Cheetah', ['Lion', 'Horse', 'Greyhound']},
	Question{'How many strings does a standard violin have?', '4', ['5', '6', '3']},
]

// shuffled returns a list in a random order. crypto.rand is safe from several threads, unlike the
// default generator.
fn shuffled[T](list []T) ![]T {
	mut out := list.clone()
	for i := out.len - 1; i > 0; i-- {
		j := int(rand.int_u64(u64(i + 1))!)
		out[i], out[j] = out[j], out[i]
	}
	return out
}

struct Score {
	user_id string
	points  int
}

// Votes is what each player picked, in the order they answered.
@[heap]
struct Votes {
mut:
	picks map[string]int // user ID to answer
}

// board is the message of a question. While it is open the buttons work; once closed they show
// which answer was right.
fn board(title string, q Question, answers []string, closed bool, result string) veyfert.MessageOptions {
	mut buttons := []discord.Component{}
	for i, answer in answers {
		buttons << discord.button(
			style:     if closed && answer == q.right { .success } else { .secondary }
			label:     answer
			custom_id: 'trivia:${i}'
			disabled:  closed
		)
	}
	return veyfert.MessageOptions{
		embeds:     [
			discord.Embed{
				title:       title
				description: '**${q.text}**\n\n${result}'
				color:       if closed { discord.colors.green } else { discord.colors.blurple }
			},
		]
		components: [discord.action_row(...buttons)]
	}
}

@[veyfert.Declare(name: 'trivia', description: 'Asks questions that everyone here can answer')]
struct Trivia {
mut:
	rounds ?int @[veyfert.Desc: 'How many questions; 3 by default'; veyfert.Max: 10; veyfert.Min: 1]
}

fn (t Trivia) run(mut ctx veyfert.CommandContext) ! {
	rounds := t.rounds or { 3 }
	mut scores := map[string]int{}
	mixed := shuffled(questions)!
	for i, q in mixed[..rounds] {
		if i > 0 {
			time.sleep(pause)
		}
		for user_id in ask(mut ctx, 'Question ${i + 1} of ${rounds}', q, i == 0)! {
			scores[user_id]++
		}
	}
	mut ranking := []Score{}
	for user_id, points in scores {
		ranking << Score{user_id, points}
	}
	ranking.sort(a.points > b.points)
	medals := ['🥇', '🥈', '🥉']
	mut lines := []string{}
	for i, score in ranking#[..10] {
		lines << '${medals[i] or { '▫️' }} <@${score.user_id}>: ${score.points}'
	}
	ctx.followup(
		embeds: [
			discord.Embed{
				title:       'Final scores'
				description: if lines.len > 0 { lines.join('\n') } else { 'Nobody got one right!' }
				color:       discord.colors.gold
			},
		]
	)!
}

// ask posts a question, collects the answers and shows the result. It returns who was right.
fn ask(mut ctx veyfert.CommandContext, title string, q Question, first bool) ![]string {
	mut answers := q.wrong.clone()
	answers << q.right
	answers = shuffled(answers)!
	open := board(title, q, answers, false, 'Time is up ${formatter.timestamp(time.now().add(time_to_answer), .relative)}.')
	message := if first {
		ctx.write(open)!
		ctx.fetch_response()!
	} else {
		ctx.followup(open)!
	}
	mut votes := &Votes{}
	ctx.collect_components(fn [mut votes, answers] (mut c veyfert.ComponentContext) ! {
		id := c.author().id.str()
		if id in votes.picks {
			c.write(content: 'You already answered this one.', ephemeral: true)!
			return
		}
		pick := c.custom_id.all_after(':').int()
		votes.picks[id] = pick
		c.write(content: 'You picked **${answers[pick]}**.', ephemeral: true)!
	},
		message_id: message.id
		anyone:     true
		timeout:    time_to_answer
	)
	right := votes.picks.keys().filter(answers[votes.picks[it]] == q.right)
	result := if right.len > 0 {
		'Right: ${right.map('<@${it}>').join(', ')}'
	} else if votes.picks.len > 0 {
		'Nobody was right.'
	} else {
		'Nobody answered.'
	}
	// The token of the interaction edits its followups too, for 15 minutes: ten rounds take four.
	ctx.client.interactions.edit_message(ctx.interaction.token, message.id, board(title,
		q, answers, true, result))!
	return right
}

fn main() {
	mut bot := veyfert.new_client(
		token:               os.getenv('DISCORD_TOKEN')
		// A game keeps its thread until it ends. With more of them, four games at once do not leave
		// the other commands waiting.
		interaction_workers: 32
	)
	bot.commands.add(Trivia{})
	guild_id := os.getenv('GUILD_ID')
	bot.upload_commands(
		guild_id:   if guild_id != '' { discord.Snowflake.parse(guild_id)! } else { none }
		cache_path: '.veyfert/trivia.json'
	)!
	bot.run()!
}
