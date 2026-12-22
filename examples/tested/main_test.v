module main

import time
import veyfert.testing

// `testing.command_with`, `component_interaction` and the rest build what Discord would send: by default
// from ana, user 7, and to bo, user 8. `bot.handle_http` runs it and returns the answer, as JSON.

fn test_a_cookie_and_one_back() {
	mut bot := testing.client(none, testing.new_transport())
	add_cookies(mut bot)

	given := bot.handle_http(testing.command_with('cookie', [
		testing.user_option('user', testing.TargetUser{}),
	]), time.second).body
	assert given.contains('<@7> gave a cookie to <@8>, who has 1 cookie.')
	assert given.contains('"custom_id":"cookie:back:7:8"')

	// ana cannot press the button that is for bo.
	refused := bot.handle_http(testing.component_interaction('cookie:back:7:8', []), time.second).body
	assert refused.contains('This cookie was not for you.')

	back := bot.handle_http(testing.component_interaction('cookie:back:7:8', [],
		user_id:  '8'
		username: 'bo'
	), time.second).body
	assert back.contains('<@8> gave a cookie back to <@7>, who has 1 cookie.')
	assert back.contains('"components":[]') // the button is gone
}

fn test_nobody_gives_cookies_to_themselves() {
	mut bot := testing.client(none, testing.new_transport())
	add_cookies(mut bot)
	answer := bot.handle_http(testing.command_with('cookie', [
		testing.user_option('user', testing.TargetUser{ user_id: '7', username: 'ana' }),
	]), time.second).body
	assert answer.contains('Cookies are for other people.')
	assert answer.contains('"flags":64') // only ana sees it
}

// Events need a gateway: this one is fake, and listens on 127.0.0.1. The requests that the bot makes go
// to `api`, which records them.
fn test_a_reaction_gives_a_cookie() ! {
	mut gateway := testing.start_gateway(31995, ['30'])!
	mut api := testing.new_transport()
	mut bot := testing.client(gateway, api)
	add_cookies(mut bot)
	spawn fn [mut bot] () {
		bot.run() or {}
	}()
	assert gateway.wait_identified(5 * time.second)

	for reaction in [
		'"user_id":"7","message_author_id":"8","emoji":{"id":null,"name":"👍"}', // not a cookie
		'"user_id":"8","message_author_id":"8","emoji":{"id":null,"name":"🍪"}', // to themselves
		'"user_id":"7","message_author_id":"8","emoji":{"id":null,"name":"🍪"}',
	] {
		gateway.dispatch('MESSAGE_REACTION_ADD', '{"channel_id":"300","message_id":"200","guild_id":"30",${reaction}}')!
	}
	sent := api.wait(1, 5 * time.second) or { return error('the bot said nothing') }
	assert sent.url.ends_with('/channels/300/messages')
	assert sent.body.contains('<@7> gave a cookie to <@8>, who has 1 cookie.')
	bot.stop()
}
