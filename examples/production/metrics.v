module main

import net
import sync
import time
import veyfert
import veyfert.rest

// Metrics counts commands and requests for Prometheus, which reads them at /metrics. They are observed
// on several threads, so a mutex guards them.
@[heap]
struct Metrics {
	started time.Time = time.now()
mut:
	mu       &sync.Mutex = sync.new_mutex()
	counters map[string]u64 // by name and labels, as Prometheus writes them
	seconds  map[string]f64
}

fn (mut m Metrics) command_ran(e veyfert.CommandEvent) {
	m.mu.lock()
	m.counters['bot_commands_total{command="${e.path}",outcome="${e.outcome}"}']++
	m.seconds['bot_command_seconds_total{command="${e.path}"}'] += e.duration.seconds()
	m.mu.unlock()
}

// request_made leaves the route out: it may have IDs in it, and each one would be another series.
fn (mut m Metrics) request_made(e rest.RestEvent) {
	m.mu.lock()
	m.counters['bot_requests_total{method="${e.method}",status="${e.status}"}']++
	m.seconds['bot_request_seconds_total{method="${e.method}"}'] += e.duration.seconds()
	m.mu.unlock()
}

// text writes everything in Prometheus's format. The cache starts empty after resuming a session, so
// `bot_guilds` then counts only the servers that Discord has mentioned since.
fn (mut m Metrics) text(mut bot veyfert.Client) string {
	mut lines := ['bot_uptime_seconds ${time.since(m.started).seconds():.0f}',
		'bot_guilds ${bot.cache.guilds().len}']
	for id in 0 .. bot.shard_total() {
		if latency := bot.shard_latency(id) {
			lines << 'bot_shard_latency_seconds{shard="${id}"} ${latency.seconds():.3f}'
		}
	}
	m.mu.lock()
	for name, value in m.counters {
		lines << '${name} ${value}'
	}
	for name, value in m.seconds {
		lines << '${name} ${value:.3f}'
	}
	m.mu.unlock()
	return lines.join('\n') + '\n'
}

// serve answers GET /metrics, one request at a time, which is all that Prometheus needs. It listens on
// 127.0.0.1; to scrape it from another machine, put it behind a proxy or change the address.
fn (mut m Metrics) serve(port int, mut bot veyfert.Client) ! {
	mut listener := net.listen_tcp(.ip, '127.0.0.1:${port}')!
	for {
		mut conn := listener.accept() or { continue }
		conn.set_read_timeout(2 * time.second)
		request := conn.read_line()
		// Closing with headers left to read would reset the connection before the answer arrives.
		for _ in 0 .. 100 {
			if conn.read_line().trim_space() == '' {
				break
			}
		}
		status, body := if request.starts_with('GET /metrics ') {
			'200 OK', m.text(mut bot)
		} else {
			'404 Not Found', ''
		}
		conn.write_string('HTTP/1.1 ${status}\r\nContent-Type: text/plain; version=0.0.4\r\nContent-Length: ${body.len}\r\nConnection: close\r\n\r\n${body}') or {}
		conn.close() or {}
	}
}
