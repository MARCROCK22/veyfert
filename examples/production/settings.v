module main

import os
import veyfert

// Settings come from the environment, so that the same program runs anywhere and no secret is in the
// code. A wrong one stops the bot before it starts, with a message that says which.
struct Settings {
	token        string
	shards       ?veyfert.ShardRange
	metrics_port int    // 0: no metrics
	data_dir     string // where the sessions are kept
	debug        bool
}

fn load_settings(env map[string]string) !Settings {
	token := env['DISCORD_TOKEN'] or { '' }
	if token == '' {
		return error('DISCORD_TOKEN is missing')
	}
	port := env['METRICS_PORT'] or { '9464' }
	if !port.is_int() || port.int() < 0 || port.int() > 65535 {
		return error('METRICS_PORT must be a port, or 0 for no metrics; it is `${port}`')
	}
	shards := env['SHARDS'] or { '' }
	return Settings{
		token:        token
		shards:       if shards == '' { none } else { ?veyfert.ShardRange(parse_shards(shards)!) }
		metrics_port: port.int()
		data_dir:     env['DATA_DIR'] or { '.veyfert' }
		debug:        env['DEBUG'] or { '' } == '1'
	}
}

// parse_shards reads '0-3/8': this process runs the shards 0 to 3 of 8.
fn parse_shards(text string) !veyfert.ShardRange {
	wrong := error('SHARDS must be like 0-3/8; it is `${text}`')
	range_, total := text.split_once('/') or { return wrong }
	first, last := range_.split_once('-') or { return wrong }
	if !first.is_int() || !last.is_int() || !total.is_int() {
		return wrong
	}
	shards := veyfert.ShardRange{
		start: first.int()
		end:   last.int() + 1
		total: total.int()
	}
	if shards.start < 0 || shards.end <= shards.start || shards.end > shards.total {
		return wrong
	}
	return shards
}

// sessions_path is a file for each process, as each one runs other shards.
fn (s Settings) sessions_path() string {
	first := if shards := s.shards { shards.start } else { 0 }
	return os.join_path(s.data_dir, 'sessions-${first}.json')
}
