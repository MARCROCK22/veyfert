module rest

// ErrorCode is Discord's JSON error code, for the errors a bot is likely to handle. Discord has
// about 250 (https://discord.com/developers/docs/topics/opcodes-and-status-codes#json): one that
// has no name here keeps its number, `int(e.error_code)`.
pub enum ErrorCode {
	general                          = 0 // also when the body had no code
	unknown_channel                  = 10003
	unknown_guild                    = 10004
	unknown_member                   = 10007
	unknown_message                  = 10008
	unknown_role                     = 10011
	unknown_user                     = 10013
	unknown_emoji                    = 10014
	unknown_webhook                  = 10015
	unknown_ban                      = 10026
	unknown_interaction              = 10062 // answered after 3 seconds
	slowmode_rate_limit              = 20016
	max_pins                         = 30003
	max_guild_roles                  = 30005
	max_webhooks                     = 30007
	max_reactions                    = 30010
	max_guild_channels               = 30013
	max_old_message_edits            = 30046
	unauthorized                     = 40001
	request_too_large                = 40005
	user_banned                      = 40007
	already_crossposted              = 40033
	interaction_already_acknowledged = 40060
	missing_access                   = 50001
	not_in_dm_channels               = 50003
	not_the_author                   = 50005 // of the message to edit
	empty_message                    = 50006
	cannot_message_user              = 50007 // their DMs are closed
	missing_permissions              = 50013
	system_message                   = 50021
	wrong_channel_type               = 50024
	invalid_webhook_token            = 50027
	too_old_to_bulk_delete           = 50034
	invalid_form_body                = 50035 // `body` says which fields
	archived_thread                  = 50083
	reaction_blocked                 = 90001
	api_overloaded                   = 130000
	thread_already_exists            = 160004
	thread_locked                    = 160005
	blocked_by_automod               = 200000
}
