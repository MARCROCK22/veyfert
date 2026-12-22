module main

import json2
import os
import sync
import time
import veyfert
import veyfert.discord
import veyfert.plugins

// A birthday bot: members save theirs with /birthday set, and the bot congratulates them that day.
// /birthday next shows the ones to come.
//
// Run it from the folder that contains veyfert:
//   DISCORD_TOKEN=... BIRTHDAY_CHANNEL_ID=... v -path "@vlib|@vmodules|$PWD" run veyfert/examples/birthdays
// BIRTHDAY_CHANNEL_ID is where it congratulates, BIRTHDAY_HOUR when (9 by default, in UTC), and
// BIRTHDAYS_FILE the file that keeps them (birthdays.json by default).

const channel_id = discord.Snowflake.parse(os.getenv('BIRTHDAY_CHANNEL_ID')) or {
	discord.Snowflake{}
}
const hour = (os.getenv_opt('BIRTHDAY_HOUR') or { '9' }).int()

enum Month {
	january = 1
	february
	march
	april
	may
	june
	july
	august
	september
	october
	november
	december
}

struct Date {
	month int
	day   int
}

fn (d Date) str() string {
	return '${d.day} ${unsafe { Month(d.month) }.str().capitalize()}'
}

// in_year is the day of the party. In years without a 29 February, it is on the 28th.
fn (d Date) in_year(year int) time.Time {
	day := if d.month == 2 && d.day == 29 && !time.is_leap_year(year) { 28 } else { d.day }
	return time.new(year: year, month: d.month, day: day)
}

// next is the first party on or after a day.
fn (d Date) next(today time.Time) time.Time {
	this_year := d.in_year(today.year)
	return if this_year < today { d.in_year(today.year + 1) } else { this_year }
}

fn midnight(t time.Time) time.Time {
	return time.new(year: t.year, month: t.month, day: t.day)
}

// Saved is what the file has.
struct Saved {
mut:
	dates     map[string]Date // by user ID
	announced string          // the last day the bot congratulated, such as 2026-12-22
}

// Birthdays runs its commands and its job on several threads, so a mutex guards it.
@[heap]
struct Birthdays {
	path string
mut:
	mu    &sync.Mutex = sync.new_mutex()
	saved Saved
}

fn load_birthdays(path string) !&Birthdays {
	mut b := &Birthdays{
		path: path
	}
	if os.exists(path) {
		b.saved = json2.decode[Saved](os.read_file(path)!)!
	}
	return b
}

// write saves the file through a temporary one, so that a crash never leaves half of it. The caller
// holds the mutex.
fn (b &Birthdays) write() ! {
	os.write_file('${b.path}.tmp', json2.encode(b.saved))!
	os.mv('${b.path}.tmp', b.path)!
}

// set saves the birthday of a user; with none, it forgets it.
fn (mut b Birthdays) set(user_id discord.Snowflake, date ?Date) ! {
	b.mu.lock()
	defer {
		b.mu.unlock()
	}
	if d := date {
		b.saved.dates[user_id.str()] = d
	} else {
		b.saved.dates.delete(user_id.str())
	}
	b.write()!
}

struct Party {
	user_id string
	day     time.Time
}

// upcoming are the next parties, the soonest first.
fn (mut b Birthdays) upcoming(now time.Time) []Party {
	today := midnight(now)
	b.mu.lock()
	mut parties := []Party{}
	for user_id, date in b.saved.dates {
		parties << Party{user_id, date.next(today)}
	}
	b.mu.unlock()
	parties.sort(a.day < b.day)
	return parties
}

// due returns who to congratulate now: once a day, from `hour` on. A bot that was off at that hour
// does it when it comes back, if the day is not over.
fn (mut b Birthdays) due(now time.Time) ![]string {
	today := now.ymmdd()
	b.mu.lock()
	defer {
		b.mu.unlock()
	}
	if now.hour < hour || b.saved.announced == today {
		return []
	}
	b.saved.announced = today
	b.write()!
	mut users := []string{}
	for user_id, date in b.saved.dates {
		if date.in_year(now.year) == midnight(now) {
			users << user_id
		}
	}
	return users
}

fn congratulate(mut b Birthdays, now time.Time, mut c veyfert.Client) ! {
	for user_id in b.due(now)! {
		c.messages.write(channel_id, content: '🎂 Happy birthday, <@${user_id}>! 🎉') or {
			c.logger.error('nobody congratulated ${user_id}: ${err}')
		}
	}
}

@[veyfert.Declare(name: 'set', description: 'Saves your birthday')]
struct SetBirthday {
	birthdays &Birthdays
mut:
	day   int   @[veyfert.Desc: 'The day'; veyfert.Max: 31; veyfert.Min: 1]
	month Month @[veyfert.Desc: 'The month']
}

fn (s SetBirthday) run(mut ctx veyfert.CommandContext) ! {
	date := Date{int(s.month), s.day}
	// 2024 was a leap year, so 29 February is fine.
	if s.day > time.days_in_month(date.month, 2024)! {
		ctx.write(content: 'There is no ${date}.', ephemeral: true)!
		return
	}
	mut birthdays := s.birthdays
	birthdays.set(ctx.author().id, date)!
	ctx.write(content: 'Saved: your birthday is on **${date}**.', ephemeral: true)!
}

@[veyfert.Declare(name: 'forget', description: 'Forgets your birthday')]
struct ForgetBirthday {
	birthdays &Birthdays
}

fn (f ForgetBirthday) run(mut ctx veyfert.CommandContext) ! {
	mut birthdays := f.birthdays
	birthdays.set(ctx.author().id, none)!
	ctx.write(content: 'Forgotten.', ephemeral: true)!
}

@[veyfert.Declare(name: 'next', description: 'Shows the next birthdays')]
struct NextBirthdays {
	birthdays &Birthdays
}

fn (n NextBirthdays) run(mut ctx veyfert.CommandContext) ! {
	mut birthdays := n.birthdays
	now := time.utc()
	mut lines := []string{}
	for party in birthdays.upcoming(now)#[..10] {
		days := int((party.day - midnight(now)) / (24 * time.hour))
		when := match days {
			0 { 'today! 🎉' }
			1 { 'tomorrow' }
			else { 'in ${days} days' }
		}
		lines << '**${Date{party.day.month, party.day.day}}** <@${party.user_id}>, ${when}'
	}
	ctx.write(
		embeds: [
			discord.Embed{
				title:       '🎂 Next birthdays'
				description: if lines.len > 0 {
					lines.join('\n')
				} else {
					'None yet. Save yours with /birthday set.'
				}
				color:       discord.colors.fuchsia
			},
		]
	)!
}

@[veyfert.Contexts('guild')]
@[veyfert.Declare(name: 'birthday', description: 'Birthdays of the server')]
struct BirthdayCommand {
mut:
	set    SetBirthday    @[veyfert.Sub]
	forget ForgetBirthday @[veyfert.Sub]
	next   NextBirthdays  @[veyfert.Sub]
}

fn main() {
	if channel_id.is_zero() {
		eprintln('Set BIRTHDAY_CHANNEL_ID to the ID of the channel to congratulate in.')
		exit(1)
	}
	path := os.getenv_opt('BIRTHDAYS_FILE') or { 'birthdays.json' }
	mut birthdays := load_birthdays(path) or { panic('cannot read ${path}: ${err}') }
	mut bot := veyfert.new_client(token: os.getenv('DISCORD_TOKEN'))
	add_commands(mut bot, birthdays)
	// Looking every minute is cheap, and a restart never misses the hour.
	mut jobs := &plugins.Scheduler{}
	jobs.every(time.minute, fn [mut birthdays] (mut c veyfert.Client) ! {
		congratulate(mut birthdays, time.utc(), mut c)!
	})
	bot.install(mut jobs)!
	guild_id := os.getenv('GUILD_ID')
	bot.upload_commands(
		guild_id:   if guild_id != '' { discord.Snowflake.parse(guild_id)! } else { none }
		cache_path: '.veyfert/birthdays.json'
	)!
	bot.run()!
}

fn add_commands(mut bot veyfert.Client, birthdays &Birthdays) {
	bot.commands.add(BirthdayCommand{
		set:    SetBirthday{
			birthdays: birthdays
		}
		forget: ForgetBirthday{
			birthdays: birthdays
		}
		next:   NextBirthdays{
			birthdays: birthdays
		}
	})
}
