module discord

import json2

fn test_a_reply_brings_the_message_it_answers() {
	m := json2.decode[Message]('{"id":"1","channel_id":"2","channel_type":11,"type":19,"content":"yes","author":{"id":"3","username":"ana"},"position":7,"nonce":123456789012345678,"mentions":[{"id":"4","username":"bob","member":{"nick":"bobby","roles":["9"]}}],"message_reference":{"type":0,"message_id":"5"},"referenced_message":{"id":"5","channel_id":"2","content":"ready?","author":{"id":"4","username":"bob"},"referenced_message":null},"reactions":[{"count":3,"count_details":{"burst":1,"normal":2},"me":true,"me_burst":false,"emoji":{"id":null,"name":"👍"},"burst_colors":["#ff0000"]}],"sticker_items":[{"id":"6","name":"wave","format_type":4}]}')!
	assert m.channel_type or { ChannelType.dm } == .public_thread
	assert m.position or { 0 } == 7
	assert (m.nonce or { Nonce{} }).text == '123456789012345678' // a double would round it
	replied := m.referenced_message or { panic('no referenced message') }
	assert replied.content == 'ready?' && replied.author.username == 'bob'
	assert replied.referenced_message == none
	assert (m.message_reference or { MessageReference{} }).kind or { MessageReferenceType.forward } == .default
	assert m.mentions[0].display_name() == 'bob'
	member := m.mentions[0].member or { panic('no member') }
	assert member.nick or { '' } == 'bobby' && member.roles == [Snowflake{9}]
	assert m.reactions[0].count == 3 && m.reactions[0].count_details.burst == 1 && m.reactions[0].me
	assert m.reactions[0].emoji.name == '👍'
	assert m.sticker_items[0].format_type == .gif
	// What the cache keeps as JSON, such as `old`, is read back the same.
	again := json2.decode[Message](json2.encode(m))!
	assert json2.encode(again) == json2.encode(m)
	assert (again.referenced_message or { panic('lost') }).content == 'ready?'
}

fn test_a_forward_brings_the_original_message() {
	m := json2.decode[Message]('{"id":"1","channel_id":"2","author":{"id":"3"},"message_reference":{"type":1,"message_id":"5","channel_id":"8"},"message_snapshots":[{"message":{"type":0,"content":"news","attachments":[{"id":"6","filename":"a.ogg","title":"A","description":"a voice","size":1,"url":"u","proxy_url":"p","ephemeral":true,"duration_secs":2.5,"waveform":"AAA=","flags":8}],"timestamp":"2026-12-19T00:00:00Z"}}]}')!
	assert (m.message_reference or { MessageReference{} }).kind or { MessageReferenceType.default } == .forward
	original := m.message_snapshots[0].message
	assert original.content == 'news'
	file := original.attachments[0]
	assert file.title or { '' } == 'A' && file.description or { '' } == 'a voice'
	assert file.ephemeral && file.is_spoiler() && file.duration_secs or { 0.0 } == 2.5
}

fn test_a_message_tells_the_interaction_it_answers() {
	m := json2.decode[Message]('{"id":"1","channel_id":"2","author":{"id":"3"},"application_id":"3","interaction_metadata":{"id":"10","type":5,"user":{"id":"4","username":"ana"},"authorizing_integration_owners":{"0":"0","1":"4"},"original_response_message_id":"12","triggering_interaction_metadata":{"id":"11","type":3,"user":{"id":"4"},"authorizing_integration_owners":{},"interacted_message_id":"13"}}}')!
	assert m.application_id or { Snowflake{} } == Snowflake{3}
	meta := m.interaction_metadata or { panic('no metadata') }
	assert meta.kind == .modal_submit && meta.user.username == 'ana'
	owners := meta.authorizing_integration_owners
	assert (owners.guild or { panic('no guild') }).is_zero() && owners.user or { Snowflake{} } == Snowflake{4}
	opened_by := meta.triggering_interaction_metadata or { panic('no trigger') }
	assert opened_by.kind == .message_component
	assert opened_by.interacted_message_id or { Snowflake{} } == Snowflake{13}
	assert opened_by.authorizing_integration_owners.guild == none
}

fn test_polls_calls_threads_and_themes_of_a_message() {
	m := json2.decode[Message]('{"id":"1","channel_id":"2","author":{"id":"3"},"poll":{"question":{"text":"Tea?"},"answers":[{"answer_id":1,"poll_media":{"text":"Yes"}},{"answer_id":2,"poll_media":{"text":"No"}}],"expiry":"2026-12-20T00:00:00Z","allow_multiselect":false,"layout_type":1,"results":{"is_finalized":false,"answer_counts":[{"id":2,"count":4,"me_voted":true}]}},"thread":{"id":"1","type":11,"name":"talk","total_message_sent":9,"thread_metadata":{"archived":false,"auto_archive_duration":60,"locked":false,"create_timestamp":"2026-12-19T00:00:00Z"},"member":{"user_id":"3","flags":1}},"call":{"participants":["3","4"],"ended_timestamp":null},"activity":{"type":3,"party_id":"p"},"application":{"id":"7","name":"Music"},"role_subscription_data":{"role_subscription_listing_id":"8","tier_name":"Gold","total_months_subscribed":2,"is_renewal":true},"shared_client_theme":{"colors":["ff0000"],"gradient_angle":90,"base_mix":50,"base_theme":4},"resolved":{"users":{"4":{"id":"4","username":"bob"}}},"mention_channels":[{"id":"5","guild_id":"6","type":5,"name":"news"}]}')!
	poll_ := m.poll or { panic('no poll') }
	assert poll_.answers[1].answer_id or { 0 } == 2
	results := poll_.results or { panic('no results') }
	assert !results.is_finalized && results.answer_counts[0].count == 4 && results.answer_counts[0].me_voted
	thread_ := m.thread or { panic('no thread') }
	assert thread_.name or { '' } == 'talk' && thread_.total_message_sent or { 0 } == 9
	assert (thread_.thread_metadata or { ThreadMetadata{} }).create_timestamp or { '' } != ''
	assert (thread_.member or { panic('no thread member') }).flags == 1
	assert (m.call or { panic('no call') }).participants.len == 2
	assert (m.activity or { panic('no activity') }).kind == .listen
	assert (m.application or { panic('no application') }).name == 'Music'
	assert (m.role_subscription_data or { panic('no data') }).is_renewal
	assert (m.shared_client_theme or { panic('no theme') }).base_theme or { BaseThemeType.unset } == .midnight
	assert (m.resolved or { panic('no resolved') }).users['4'].username == 'bob'
	assert m.mention_channels[0].kind == .guild_announcement
}

fn test_role_colors_and_tags() {
	// Discord writes the tags that are true as null.
	booster := json2.decode[Role]('{"id":"1","name":"boosters","color":1,"colors":{"primary_color":1,"secondary_color":2,"tertiary_color":null},"tags":{"premium_subscriber":null}}')!
	assert booster.colors.secondary_color or { 0 } == 2 && booster.colors.tertiary_color == none
	tags := booster.tags or { panic('no tags') }
	assert tags.premium_subscriber && !tags.guild_connections && tags.bot_id == none
	assert json2.encode(tags) == '{"premium_subscriber":null}'
	assert (json2.decode[Role](json2.encode(booster))!.tags or { panic('lost') }).premium_subscriber
	bot := json2.decode[Role]('{"id":"1","tags":{"bot_id":"1574614571480522812","integration_id":"5"}}')!
	bot_tags := bot.tags or { panic('no tags') }
	assert bot_tags.bot_id or { Snowflake{} } == Snowflake{1574614571480522812}
	assert !bot_tags.premium_subscriber
	assert json2.encode(bot_tags) == '{"bot_id":"1574614571480522812","integration_id":"5"}'
	assert json2.decode[Role]('{"id":"1"}')!.tags == none
}

fn test_forum_channels_and_guild_settings() {
	forum := json2.decode[Channel]('{"id":"1","type":15,"available_tags":[{"id":"2","name":"bug","moderated":true,"emoji_id":null,"emoji_name":"🐛"}],"default_reaction_emoji":{"emoji_id":"3","emoji_name":null},"default_sort_order":1,"default_forum_layout":2,"default_auto_archive_duration":1440,"default_thread_rate_limit_per_user":5}')!
	assert forum.available_tags[0].moderated && forum.available_tags[0].emoji_name or { '' } == '🐛'
	assert (forum.default_reaction_emoji or { DefaultReaction{} }).emoji_id or { Snowflake{} } == Snowflake{3}
	assert forum.default_sort_order or { SortOrderType.latest_activity } == .creation_date
	assert forum.default_forum_layout or { ForumLayoutType.not_set } == .gallery_view
	assert forum.default_auto_archive_duration or { ThreadAutoArchiveDuration.one_hour } == .one_day
	guild := json2.decode[Guild]('{"id":"1","default_message_notifications":1,"explicit_content_filter":2,"mfa_level":1,"system_channel_flags":3,"safety_alerts_channel_id":"4","approximate_member_count":10,"incidents_data":{"invites_disabled_until":"2026-12-20T00:00:00Z","raid_detected_at":null},"welcome_screen":{"description":"Hi","welcome_channels":[{"channel_id":"5","description":"Rules"}]}}')!
	assert guild.default_message_notifications == .only_mentions
	assert guild.explicit_content_filter == .all_members && guild.mfa_level == .elevated
	assert guild.approximate_member_count or { 0 } == 10
	assert (guild.incidents_data or { panic('no data') }).invites_disabled_until or { '' } != ''
	assert (guild.welcome_screen or { panic('no screen') }).welcome_channels.len == 1
}

fn test_interactions_tell_where_they_ran() {
	i := json2.decode[Interaction]('{"id":"1","application_id":"2","type":2,"token":"t","version":1,"context":1,"channel":{"id":"3","type":1},"guild":{"id":"4","features":["COMMUNITY"]},"attachment_size_limit":10485760,"authorizing_integration_owners":{"1":"5"},"entitlements":[{"id":"6","sku_id":"7","application_id":"2","type":8}],"data":{"id":"8","name":"x","type":1,"guild_id":"4"}}')!
	assert i.context or { InteractionContextType.guild } == .bot_dm
	assert (i.channel or { panic('no channel') }).kind == .dm
	assert (i.guild or { panic('no guild') }).features == ['COMMUNITY']
	assert i.attachment_size_limit == 10485760 && i.entitlements[0].kind == .application_subscription
	assert i.authorizing_integration_owners.user or { Snowflake{} } == Snowflake{5}
	assert (i.data or { InteractionData{} }).guild_id or { Snowflake{} } == Snowflake{4}
}

fn test_activities_and_their_odd_timestamps() {
	p := json2.decode[MemberPresence]('{"user":{"id":"1"},"status":"online","client_status":{"vr":"online"},"activities":[{"name":"Game","type":0,"created_at":1766102400123,"timestamps":{"start":1766102400000.5,"end":99999999999999999999999},"party":{"id":"p","size":[2,5]},"assets":{"large_image":"hash"},"secrets":{"match":"m"},"buttons":["Play"],"status_display_type":2,"instance":true}]}')!
	a := p.activities[0]
	assert a.created_at == 1766102400123
	assert (a.timestamps or { ActivityTimestamps{} }).start or { i64(0) } == 1766102400000
	assert (a.party or { panic('no party') }).size == [2, 5]
	assert (a.assets or { panic('no assets') }).large_image or { '' } == 'hash'
	assert (a.secrets or { panic('no secrets') }).match_ or { '' } == 'm'
	assert a.buttons == ['Play'] && a.instance
	assert a.status_display_type or { StatusDisplayType.name } == .details
	assert p.client_status.vr or { '' } == 'online'
}

fn test_user_server_tag_and_nameplate() {
	u := json2.decode[User]('{"id":"1","username":"ana","primary_guild":{"identity_guild_id":"2","identity_enabled":true,"tag":"VLNG","badge":"b"},"collectibles":{"nameplate":{"sku_id":"3","asset":"a/","label":"","palette":"violet"}}}')!
	assert (u.primary_guild or { panic('no guild') }).tag or { '' } == 'VLNG'
	plate := (u.collectibles or { panic('no collectibles') }).nameplate or { Nameplate{} }
	assert plate.palette == 'violet'
	plain := json2.decode[User]('{"id":"1","username":"ana","primary_guild":null,"collectibles":null}')!
	assert plain.primary_guild == none && plain.collectibles == none
}

fn test_what_is_only_received_is_not_sent() {
	assert json2.encode(Embed{
		title: 'a'
		image: Media{
			url: 'u'
		}
	}) == '{"title":"a","image":{"url":"u"},"fields":[]}'
	assert json2.encode(poll('Tea?', ['Yes'], 1, false)) == '{"question":{"text":"Tea?"},"answers":[{"poll_media":{"text":"Yes"}}],"allow_multiselect":false,"duration":1}'
	e := json2.decode[Embed]('{"type":"video","video":{"url":"v","width":640},"provider":{"name":"YouTube"},"thumbnail":{"url":"t","proxy_url":"p","height":360},"flags":16}')!
	assert e.kind or { '' } == 'video' && (e.video or { panic('no video') }).width or { 0 } == 640
	assert (e.provider or { panic('no provider') }).name or { '' } == 'YouTube'
	assert (e.thumbnail or { Media{} }).proxy_url or { '' } == 'p'
}

fn test_flags_have_names_and_keep_what_discord_adds_later() ! {
	text := '{"id":"1","channel_id":"2","author":{"id":"3","public_flags":65536},"flags":1073745920,"attachments":[{"id":"6","filename":"a.png","size":1,"url":"u","proxy_url":"p","flags":88}],"actor":{"id":"4","username":"ana"}}'
	m := json2.decode[Message](text)!
	assert m.flags.has(.suppress_notifications) && m.flags.has(.ephemeral) == false
	assert m.author.public_flags == .verified_bot
	assert m.attachments[0].is_spoiler() && m.attachments[0].flags.all(.explicit_content | .gore_content)
	assert !m.attachments[0].flags.has(.self_harm_content)
	assert (m.actor or { panic('no actor') }).username == 'ana'
	encoded := json2.encode(m)
	assert encoded.contains('"flags":1073745920')
	// A message without them has no flag set.
	plain := json2.decode[Message]('{"id":"1","channel_id":"2","author":{"id":"3"}}')!
	assert int(plain.flags) == 0 && plain.actor == none
}

fn test_flags_have_discords_values() {
	assert int(MessageFlags.ephemeral) == 1 << 6
	assert int(MessageFlags.failed_to_mention_some_roles_in_thread) == 1 << 8
	assert int(MessageFlags.suppress_notifications) == 1 << 12
	assert int(MessageFlags.components_v2) == 1 << 15
	assert int(AttachmentFlags.spoiler) == 1 << 3
	assert int(AttachmentFlags.self_harm_content) == 1 << 7
	assert int(EmbedFlags.explicit_content) == 1 << 4
	assert int(EmbedFlags.self_harm_content) == 1 << 7
	assert int(MediaFlags.animated) == 1 && int(MediaFlags.embed_animated) == 1 << 5
	assert int(ContentScanFlags.self_harm_content) == 1 << 2
	assert int(ChannelFlags.pinned) == 1 << 1
	assert int(ChannelFlags.obfuscated) == 1 << 17
	assert int(ChannelFlags.spoiler_channel) == 1 << 21
	assert int(UserFlags.hypesquad_bravery) == 1 << 6
	assert int(UserFlags.team_pseudo_user) == 1 << 10
	assert int(UserFlags.bug_hunter_level_2) == 1 << 14
	assert int(UserFlags.bot_http_interactions) == 1 << 19
	assert int(MemberFlags.automod_quarantined_username) == 1 << 7
	assert int(MemberFlags.automod_quarantined_guild_tag) == 1 << 10
	assert int(SystemChannelFlags.suppress_role_subscription_purchase_notification_replies) == 1 << 5
	assert int(ApplicationFlags.gateway_message_content_limited) == 1 << 19
	assert int(ApplicationFlags.application_command_badge) == 1 << 23
	assert int(ActivityFlags.embedded) == 1 << 8
	assert int(SkuFlags.user_subscription) == 1 << 8
}

fn test_a_channel_that_the_bot_cannot_view() ! {
	hidden := json2.decode[Channel]('{"id":"5","type":0,"name":"___hidden___","position":3,"flags":131072}')!
	assert hidden.is_obfuscated()
	assert !json2.decode[Channel]('{"id":"5","type":0,"name":"general"}')!.is_obfuscated()
}

fn test_media_of_embeds_and_components() ! {
	embed := json2.decode[Embed]('{"type":"link","flags":16,"thumbnail":{"url":"u","flags":32},"audio":{"url":"a.mp3","proxy_url":"p","content_type":"audio/mpeg","description":"a song"}}')!
	assert (embed.flags or { panic('no flags') }) == .explicit_content
	assert (embed.thumbnail or { panic('no thumbnail') }).is_animated()
	audio := embed.audio or { panic('no audio') }
	assert audio.content_type or { '' } == 'audio/mpeg' && audio.description or { '' } == 'a song'
	media := json2.decode[Media]('{"url":"u","flags":1,"attachment_id":"7","content_scan_metadata":{"flags":2}}')!
	assert media.is_animated() && media.attachment_id or { Snowflake{} } == Snowflake{7}
	assert (media.content_scan_metadata or { panic('no scan') }).flags == .gore_content
	assert !Media{
		url: 'u'
	}.is_animated()
	assert json2.encode(Media{ url: 'u' }) == '{"url":"u"}'
}
