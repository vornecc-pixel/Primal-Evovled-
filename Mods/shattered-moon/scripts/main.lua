local sf2 = require("sf2")

-- The Shattered Moon is an additive, three-act expansion. It owns its pages,
-- locations, fighters, battles, gear, story state, achievements, and effects.

local crest = sf2.assets.sprite("sprites/shattered_moon_crest")
local moon_art = sf2.assets.sprite("sprites/shattered_moon_map")
local ash_art = sf2.assets.sprite("sprites/ashen_gate_map")
local glass_art = sf2.assets.sprite("sprites/glass_observatory_map")
local vault_art = sf2.assets.sprite("sprites/starless_vault_map")
local vault_echo_portrait = sf2.assets.sprite("sprites/vault_echo_portrait")
local astral_sever_icon = sf2.assets.sprite("sprites/astral_sever_icon")
local moon_prologue_left = sf2.assets.sprite("sprites/moon_prologue_left")
local moon_prologue_right = sf2.assets.sprite("sprites/moon_prologue_right")
local moon_acts_left = sf2.assets.sprite("sprites/moon_acts_left")
local moon_acts_right = sf2.assets.sprite("sprites/moon_acts_right")
local moon_versus_left = sf2.assets.sprite("sprites/moon_versus_left")
local moon_versus_right = sf2.assets.sprite("sprites/moon_versus_right")
local regent_portrait = sf2.assets.sprite("sprites/hollow_regent_portrait")
local warden_portrait = sf2.assets.sprite("sprites/ashen_warden_portrait")
local bellkeeper_portrait = sf2.assets.sprite("sprites/bellkeeper_portrait")
local choirmaster_portrait = sf2.assets.sprite("sprites/glass_choirmaster_portrait")
local moonbreaker_icon = sf2.assets.sprite("sprites/moonbreaker_icon")
local cinder_vow_icon = sf2.assets.sprite("sprites/cinder_vow_icon")
local glasswake_icon = sf2.assets.sprite("sprites/glasswake_icon")
local moonwarden_armor_icon = sf2.assets.sprite("sprites/moonwarden_armor_icon")
local starless_helm_icon = sf2.assets.sprite("sprites/starless_helm_icon")
local moon_theme = sf2.assets.audio("audio/shattered_moon_theme")
local moon_chime = sf2.assets.audio("audio/moon_chime")
local glass_clash = sf2.assets.audio("audio/glass_clash")
local base_fighter = sf2.fighters.get("core:warrior-templates/default")
local katana_model = sf2.assets.model("core:gamedata/models/mdl_weapon_katana_ritual")

local moon_page = sf2.map.register { id = "shattered_moon", art = moon_art }
local ash_page = sf2.map.register { id = "ashfall_causeway", art = ash_art }
local glass_page = sf2.map.register { id = "glass_choir", art = glass_art }
local vault_page = sf2.map.register { id = "starless_vault", art = vault_art }
local raid_page = sf2.map.register { id = "lunar_depths", art = glass_art, underworld = true }

local function stage(id, art, color, tags)
    return sf2.world.register {
        id = id,
        color = color,
        width = 1936,
        height = 1024,
        wall = 220,
        tags = tags,
        layers = {
            { images = { { sprite = art, width = 1936, height = 1024 } } },
            { fighters = { player_x = 868, enemy_x = 1068 } },
        },
    }
end

local moon_arena = stage("shattered_observatory", moon_art, "#111526", { "night", "otherworld" })
local ash_arena = stage("ashen_causeway", ash_art, "#201611", { "night", "fire", "otherworld" })
local glass_arena = stage("prism_hall", glass_art, "#11172A", { "night", "otherworld" })
local vault_arena = stage("starless_vault_arena", vault_art, "#090812", { "night", "dark", "otherworld" })

-- Each ability is attached only to its own expansion gear item; none globally
-- changes the game's existing perk balance.
local eclipse_rhythm = sf2.perks.register {
    id = "eclipse_rhythm",
    display_name = sf2.text.get("perk.moon_rhythm.name"),
    description = sf2.text.get("perk.moon_rhythm.description"),
    behavior = {
        on_critical = function(_, fighter)
            fighter:change_health(0.02)
        end,
    },
}

local ashen_resolve = sf2.perks.register {
    id = "ashen_resolve",
    display_name = sf2.text.get("perk.ashen_resolve.name"),
    description = sf2.text.get("perk.ashen_resolve.description"),
    behavior = {
        on_damage_resolving = function(_, fighter, event)
            if event.damage > 0 then fighter:scale_incoming_damage(0.92) end
        end,
    },
}

local prism_focus = sf2.perks.register {
    id = "prism_focus",
    display_name = sf2.text.get("perk.prism_focus.name"),
    description = sf2.text.get("perk.prism_focus.description"),
    behavior = {
        on_critical = function(_, fighter)
            fighter:add_magic_charge(0.04)
        end,
    },
}

local void_guard = sf2.perks.register {
    id = "void_guard",
    display_name = sf2.text.get("perk.void_guard.name"),
    description = sf2.text.get("perk.void_guard.description"),
    behavior = {
        state = { lifetime = "round", fields = { guarded = false } },
        on_damage_resolving = function(self, fighter, event)
            if not self.state.guarded and event.damage > 0 then
                fighter:scale_incoming_damage(0.82)
                self.state.guarded = true
            end
        end,
    },
}

local function reward_katana(id, name_key, icon, perk, shop_level, coin_price)
    return sf2.items.register {
        category = "weapon",
        id = id,
        display_name = sf2.text.get(name_key),
        icon = icon,
        model = katana_model,
        subtype = "Katana",
        perk = perk,
        shop = { level = shop_level, price = { coins = coin_price } },
    }
end

-- Previously reward-only prototypes are now also offered in the weapon shop.
local moonbreaker = reward_katana("moonbreaker", "item.moonblade.name", moonbreaker_icon, eclipse_rhythm, 1, 1200)
local lunar_tether = reward_katana("lunar_tether", "item.lunar_tether.name", sf2.assets.sprite("sprites/lunar_tether_icon"), eclipse_rhythm, 6, 1800)
local cinder_vow = reward_katana("cinder_vow", "item.cinder_vow.name", cinder_vow_icon, ashen_resolve, 10, 2500)
local bellbreaker = reward_katana("bellbreaker", "item.bellbreaker.name", sf2.assets.sprite("sprites/bellbreaker_icon"), ashen_resolve, 16, 3600)
local glasswake = reward_katana("glasswake", "item.glasswake.name", glasswake_icon, prism_focus, 20, 4700)
local glasswake_twins = reward_katana("glasswake_twins", "item.glasswake_twins.name", sf2.assets.sprite("sprites/glasswake_twins_icon"), prism_focus, 24, 5800)
local astral_sever = reward_katana("astral_sever", "item.astral_sever.name", astral_sever_icon, void_guard, 28, 7400)
local starfall_pike = reward_katana("starfall_pike", "item.starfall_pike.name", sf2.assets.sprite("sprites/starfall_pike_icon"), void_guard, 32, 9200)

-- New gear uses original shop icons and compatible stock gear models; bespoke
-- 3D armor and helmet meshes are not part of this release.
local moonwarden_plate = sf2.items.register {
    category = "armor",
    id = "moonwarden_plate",
    display_name = sf2.text.get("item.moonwarden_plate.name"),
    icon = moonwarden_armor_icon,
    model = sf2.assets.model("core:gamedata/models/mdl_armor_mantle_of_night"),
    perk = ashen_resolve,
    shop = { level = 2, price = { coins = 2200 } },
}

local starless_helm = sf2.items.register {
    category = "helm",
    id = "starless_helm",
    display_name = sf2.text.get("item.starless_helm.name"),
    icon = starless_helm_icon,
    model = sf2.assets.model("core:gamedata/models/mdl_helm_moon_crown"),
    perk = eclipse_rhythm,
    shop = { level = 8, price = { coins = 3400 } },
}

local function rival(id, name_key, tactic, health_bars, avatar)
    local definition = {
        id = id,
        fighter = base_fighter,
        first_name = sf2.text.get(name_key),
        tactic = tactic,
    }
    if health_bars then
        definition.health_bars = health_bars
        definition.visible_health_bars = math.min(health_bars, 6)
    end
    if avatar then definition.avatar = avatar end
    return sf2.fighters.register(definition)
end

local veyr = rival("veyr", "fighter.veyr.name", "Standard")
local warden = rival("ashen_warden", "fighter.ash.name", "Aggressive", nil, warden_portrait)
local curator = rival("last_curator", "fighter.curator.name", "Standard")
local duelist = rival("shardbound_duelist", "fighter.duelist.name", "Aggressive")
local regent = rival("hollow_regent", "fighter.regent.name", "Aggressive", 8, regent_portrait)
local regent_echo = rival("regent_echo", "fighter.regent_echo.name", "Aggressive", 10, regent_portrait)
local cinder_scribe = rival("cinder_scribe", "fighter.cinder_scribe.name", "Standard")
local ash_cantor = rival("ash_cantor", "fighter.ash_cantor.name", "Aggressive", nil, warden_portrait)
local bellkeeper = rival("last_bellkeeper", "fighter.bellkeeper.name", "Aggressive", 7, bellkeeper_portrait)
local lenskeeper = rival("pale_lenskeeper", "fighter.lenskeeper.name", "Standard")
local glass_choirmaster = rival("glass_choirmaster", "fighter.glass_choirmaster.name", "Aggressive", 7, choirmaster_portrait)
local regent_unbound = rival("regent_unbound", "fighter.regent_unbound.name", "Aggressive", 12, regent_portrait)
local raid_echo = rival("regent_raid_echo", "fighter.regent_unbound.name", "Aggressive", 18, regent_portrait)
local vault_sentinel = rival("vault_sentinel", "fighter.vault_sentinel.name", "Standard", 8, vault_echo_portrait)
local void_curator = rival("void_curator", "fighter.void_curator.name", "Aggressive", 10, vault_echo_portrait)
local astral_echo = rival("astral_echo", "fighter.astral_echo.name", "Aggressive", 14, vault_echo_portrait)

local function create_battle(id, title_key, description_key, page, location, art, x, y, enemy, level, options)
    options = options or {}
    local opponent = {
        fighter = enemy,
        level = level,
        health_bars = options.opponent_health_bars,
        visible_health_bars = options.opponent_visible_bars,
        health_marks = options.health_marks,
        avatar = options.avatar,
    }
    local fight = {
        rounds = options.rounds or 1,
        round_time = options.round_time or 99,
        opponents = { opponent },
        rewards = { [1] = options.reward or { coins = 150, experience = 250 } },
    }
    if options.rules then fight.rules = options.rules end

    local battle = sf2.battles.register {
        id = id,
        page = page,
        x = x,
        y = y,
        type = options.type or "story",
        title = sf2.text.get(title_key),
        description = sf2.text.get(description_key),
        location = location,
        preview = art,
        icons = { base = crest, active = crest },
        music = moon_theme,
        fights = { fight },
    }

    -- Mirror the story-battle tutorial: every standalone map battle also has a
    -- repeatable local mode. These are offline and make each encounter replayable.
    sf2.modes.register { id = id, fights = battle.fights, repeatable = true }
    return battle
end

local battles = {
    -- Act I: The Broken Signal
    create_battle("moon_approach", "battle.approach.name", "battle.approach.description", moon_page, moon_arena, moon_art, -520, -170, veyr, 8,
        { type = "story", reward = { coins = 180, experience = 300 } }),
    create_battle("ashen_gate", "battle.gate.name", "battle.gate.description", moon_page, moon_arena, moon_art, -300, 90, warden, 12,
        { type = "challenge", avatar = warden_portrait, rules = { { kind = "no_button", name = "Magic", target = "player" } }, reward = { coins = 260, experience = 450 } }),
    create_battle("glass_observatory", "battle.observatory.name", "battle.observatory.description", moon_page, moon_arena, moon_art, -70, -130, curator, 16,
        { type = "challenge", rules = { { kind = "random", refresh = "each_round", no_doubles = true, rules = {
            { kind = "no_button", name = "Ranged", target = "player" },
            { kind = "no_button", name = "Magic", target = "player" },
        } } }, reward = { coins = 340, experience = 600 } }),
    create_battle("shardbound_duel", "battle.twin.name", "battle.twin.description", moon_page, moon_arena, moon_art, 180, 100, duelist, 21,
        { type = "bosses", rules = { { kind = "hot_ground", frames = 90, target = "player", nodes = { { name = "root", axis = "X", min = -160, max = 160 } } } }, reward = { coins = 480, experience = 800, items = { { item = lunar_tether } } } }),
    create_battle("hollow_regent", "battle.regent.name", "battle.regent.description", moon_page, moon_arena, moon_art, 430, -110, regent, 27,
        { type = "final", round_time = 300, opponent_health_bars = 8, opponent_visible_bars = 4, avatar = regent_portrait,
          rules = { { kind = "regeneration", rate = 0.0005, frames_after_hit = 180, target = "opponent" } }, reward = { coins = 800, experience = 1400 } }),
    create_battle("moonfall_rematch", "battle.rematch.name", "battle.rematch.description", moon_page, moon_arena, moon_art, 650, 160, regent_echo, 34,
        { type = "survival", round_time = 300, opponent_health_bars = 10, opponent_visible_bars = 5, avatar = regent_portrait,
          rules = { { kind = "no_perks", target = "opponent" } }, reward = { coins = 1100, experience = 1900 } }),

    -- Act II: The Ashen Causeway
    create_battle("cinder_crossing", "battle.cinder.name", "battle.cinder.description", ash_page, ash_arena, ash_art, -420, -110, cinder_scribe, 30,
        { type = "story", reward = { coins = 700, experience = 1100 } }),
    create_battle("choir_of_ash", "battle.ash_choir.name", "battle.ash_choir.description", ash_page, ash_arena, ash_art, -80, 110, ash_cantor, 34,
        { type = "challenge", avatar = warden_portrait, rules = { { kind = "no_button", name = "Ranged", target = "player" } }, reward = { coins = 850, experience = 1350 } }),
    create_battle("last_bellkeeper", "battle.bellkeeper.name", "battle.bellkeeper.description", ash_page, ash_arena, ash_art, 300, -40, bellkeeper, 38,
        { type = "bosses", round_time = 180, opponent_health_bars = 7, opponent_visible_bars = 4,
          rules = { { kind = "hot_ground", frames = 100, target = "player", nodes = { { name = "root", axis = "X", min = -150, max = 150 } } } },
          reward = { coins = 1300, experience = 2200, items = { { item = cinder_vow }, { item = bellbreaker } } } }),

    -- Act III: The Glass Choir
    create_battle("pale_lens", "battle.lenskeeper.name", "battle.lenskeeper.description", glass_page, glass_arena, glass_art, -420, 100, lenskeeper, 40,
        { type = "story", reward = { coins = 1000, experience = 1700 } }),
    create_battle("glass_choir_boss", "battle.glass_choir.name", "battle.glass_choir.description", glass_page, glass_arena, glass_art, -60, -130, glass_choirmaster, 44,
        { type = "bosses", round_time = 240, opponent_health_bars = 7, opponent_visible_bars = 4,
          rules = { { kind = "random", refresh = "each_round", no_doubles = true, rules = {
              { kind = "no_button", name = "Magic", target = "player" },
              { kind = "no_button", name = "Ranged", target = "player" },
          } } }, reward = { coins = 1500, experience = 2500, items = { { item = glasswake }, { item = glasswake_twins } } } }),
    create_battle("regent_unbound", "battle.unbound.name", "battle.unbound.description", glass_page, glass_arena, glass_art, 330, 120, regent_unbound, 50,
        { type = "final", round_time = 300, opponent_health_bars = 12, opponent_visible_bars = 6, health_marks = { 4, 8 }, avatar = regent_portrait,
          rules = { { kind = "regeneration", rate = 0.00035, frames_after_hit = 180, target = "opponent" } },
          reward = { coins = 2200, experience = 4000, items = { { item = moonbreaker } } } }),
}

-- Optional post-game route: the true engine beneath the observatory can only be reached
-- after the Regent is defeated. It keeps its own three-step unlock chain.
local vault_battles = {
    create_battle("vault_threshold", "battle.vault_threshold.name", "battle.vault_threshold.description", vault_page, vault_arena, vault_art, -320, -80, vault_sentinel, 49,
        { type = "challenge", avatar = vault_echo_portrait, rules = { { kind = "no_button", name = "Magic", target = "player" } }, reward = { coins = 1800, experience = 2800 } }),
    create_battle("vault_silence", "battle.vault_silence.name", "battle.vault_silence.description", vault_page, vault_arena, vault_art, 0, 100, void_curator, 51,
        { type = "bosses", round_time = 240, opponent_health_bars = 10, opponent_visible_bars = 5, avatar = vault_echo_portrait,
          rules = { { kind = "random", refresh = "each_round", no_doubles = true, rules = {
              { kind = "no_button", name = "Ranged", target = "player" },
              { kind = "no_button", name = "Magic", target = "player" },
          } } }, reward = { coins = 2400, experience = 3600 } }),
    create_battle("starless_heart", "battle.starless_heart.name", "battle.starless_heart.description", vault_page, vault_arena, vault_art, 330, -80, astral_echo, 52,
        { type = "final", round_time = 300, opponent_health_bars = 14, opponent_visible_bars = 7, health_marks = { 5, 10 }, avatar = vault_echo_portrait,
          rules = { { kind = "regeneration", rate = 0.0003, frames_after_hit = 220, target = "opponent" } },
          reward = { coins = 3200, experience = 5000, items = { { item = astral_sever }, { item = starfall_pike } } } }),
}
local vault_battle_ids = { "vault_threshold", "vault_silence", "starless_heart" }

local battle_ids = {
    "moon_approach", "ashen_gate", "glass_observatory", "shardbound_duel", "hollow_regent", "moonfall_rematch",
    "cinder_crossing", "choir_of_ash", "last_bellkeeper", "pale_lens", "glass_choir_boss", "regent_unbound",
}

-- Optional Underworld raid: a separate endurance challenge with a raid shield.
local raid_battle = sf2.battles.register {
    id = "regent_echo_raid",
    page = raid_page,
    x = 180,
    y = -80,
    type = "raid",
    title = sf2.text.get("battle.raid.name"),
    description = sf2.text.get("battle.raid.description"),
    location = glass_arena,
    preview = glass_art,
    icons = { base = crest, active = crest },
    music = moon_theme,
    fights = { {
        rounds = 1,
        round_time = 300,
        opponents = { { fighter = raid_echo, level = 52, health_bars = 18, visible_health_bars = 9, health_marks = { 6, 12 }, avatar = regent_portrait } },
        rules = { { kind = "regeneration", rate = 0.00025, frames_after_hit = 240, target = "opponent" } },
        rewards = { [1] = { coins = 3000, experience = 5000, currencies = { { currency = "ForgeMaterial2", expected = 80 } } } },
    } },
}
sf2.modes.register { kind = "raid", id = "regent_echo_raid", fights = raid_battle.fights, repeatable = true, reset_on_loss = true }

-- Mod-owned campaign state and profile achievements.
sf2.state.register {
    version = 1,
    fields = { intro_seen = false, ash_intro_seen = false, glass_intro_seen = false, ending_seen = false },
}
local chapter_wins = sf2.counters.register { id = "chapter_wins", maximum = 100000 }
local boss_wins = sf2.counters.register { id = "boss_wins", maximum = 100000 }
local vault_heart_wins = sf2.counters.register { id = "vault_heart_wins", maximum = 100000 }
sf2.achievements.register {
    id = "first_shard", counter = chapter_wins, threshold = 1,
    title = sf2.text.get("achievement.first_shard.name"),
    description = sf2.text.get("achievement.first_shard.description"),
    icon = crest,
}
sf2.achievements.register {
    id = "shattered_crown", counter = boss_wins, threshold = 3, hidden = true,
    title = sf2.text.get("achievement.shattered_crown.name"),
    description = sf2.text.get("achievement.shattered_crown.description"),
    icon = regent_portrait,
}
sf2.achievements.register {
    id = "heart_beneath_the_moon", counter = vault_heart_wins, threshold = 1,
    title = sf2.text.get("achievement.vault_heart.name"),
    description = sf2.text.get("achievement.vault_heart.description"),
    icon = astral_sever_icon,
}

local function register_intro(fight, state_key, title_key, line1_key, line2_key, button_key)
    sf2.story.before_fight(fight, function(request)
        if sf2.state.get(state_key) then return true end
        local accepted = sf2.story.play_sequence {
            steps = { { dialog = {
                title = sf2.text.get(title_key),
                lines = { { text = sf2.text.get(line1_key) }, { text = sf2.text.get(line2_key) } },
                button = sf2.text.get(button_key),
            } } },
            on_complete = function()
                sf2.state.set { [state_key] = true }
                if sf2.story.fight_pending(request) then sf2.story.resume_fight(request) end
            end,
            on_cancel = function() sf2.story.cancel_fight(request) end,
        }
        if not accepted then return false end
        return nil
    end)
end

register_intro(battles[1].fights[1], "intro_seen", "story.oracle.name", "story.intro.line1", "story.intro.line2", "story.continue")
register_intro(battles[7].fights[1], "ash_intro_seen", "story.ash_speaker", "story.ash.line1", "story.ash.line2", "story.continue")
register_intro(battles[10].fights[1], "glass_intro_seen", "story.glass_speaker", "story.glass.line1", "story.glass.line2", "story.continue")

-- The optional epilogue uses the saved win record instead of extending mod state,
-- so it remains compatible with saves created by earlier versions of the pack.
sf2.story.before_fight(vault_battles[1].fights[1], function(request)
    if sf2.profile.fight(vault_battles[1].fights[1]).wins > 0 then return true end
    local accepted = sf2.story.play_sequence {
        steps = { { dialog = {
            title = sf2.text.get("story.vault.name"),
            lines = { { text = sf2.text.get("story.vault.line1") }, { text = sf2.text.get("story.vault.line2") } },
            button = sf2.text.get("story.continue"),
        } } },
        on_complete = function()
            if sf2.story.fight_pending(request) then sf2.story.resume_fight(request) end
        end,
        on_cancel = function() sf2.story.cancel_fight(request) end,
    }
    if not accepted then return false end
    return nil
end)

-- Preview access: make the full expansion visible and unlocked as soon as a
-- campaign session starts, including for a level-1 profile.
sf2.story.on("session", function()
    for _, battle in ipairs(battles) do
        sf2.map.reveal { battle = battle, locked = false }
    end
    sf2.map.reveal { battle = raid_battle, locked = false }
end)

local progression = {}
local boss_fights = {}
local own_fights = {}
for index, id in ipairs(battle_ids) do
    local fight_id = sf2.mod.id .. ":fights/" .. id .. "_1"
    own_fights[fight_id] = true
    if index < #battles then progression[fight_id] = index + 1 end
    if index == 5 or index == 9 or index == 11 or index == 12 then boss_fights[fight_id] = true end
end
local raid_fight_id = sf2.mod.id .. ":fights/regent_echo_raid_1"
own_fights[raid_fight_id] = true
boss_fights[raid_fight_id] = true
local final_fight_id = sf2.mod.id .. ":fights/regent_unbound_1"
local vault_final_fight_id = sf2.mod.id .. ":fights/starless_heart_1"
local vault_progression = {}
for index, id in ipairs(vault_battle_ids) do
    local fight_id = sf2.mod.id .. ":fights/" .. id .. "_1"
    own_fights[fight_id] = true
    if index < #vault_battles then vault_progression[fight_id] = index + 1 end
    if index > 1 then boss_fights[fight_id] = true end
end

local function show_vault_route(next_unlocked)
    for index, battle in ipairs(vault_battles) do
        sf2.map.reveal { battle = battle }
        sf2.map.lock { battle = battle, locked = index > next_unlocked }
    end
end

-- Keep the post-game route visible and unlocked in preview sessions too.
sf2.story.on("session", function()
    show_vault_route(#vault_battles)
end)

local function on_expansion_win(event)
    if event.result ~= "win" or not own_fights[event.fight] then return end
    -- The optional raid should count as a boss win, but not as a campaign chapter.
    if event.fight ~= raid_fight_id then sf2.counters.add(chapter_wins, 1) end
    if boss_fights[event.fight] then sf2.counters.add(boss_wins, 1) end

    local next_index = progression[event.fight]
    if next_index then
        local unlocked = sf2.map.lock { battle = battles[next_index], locked = false }
        if unlocked then sf2.map.focus(battles[next_index]) end
    end

    local vault_next_index = vault_progression[event.fight]
    if vault_next_index then
        local unlocked = sf2.map.lock { battle = vault_battles[vault_next_index], locked = false }
        if unlocked then sf2.map.focus(vault_battles[vault_next_index]) end
    end

    if event.fight == final_fight_id then
        show_vault_route(1)
        sf2.map.focus(vault_battles[1])
    elseif event.fight == vault_final_fight_id then
        sf2.counters.add(vault_heart_wins, 1)
    end

    if event.fight == final_fight_id and not sf2.state.get("ending_seen") then
        local accepted = sf2.story.play_sequence {
            steps = { { dialog = {
                title = sf2.text.get("story.ending.name"),
                lines = { { text = sf2.text.get("story.ending.line1") }, { text = sf2.text.get("story.ending.line2") } },
                button = sf2.text.get("story.ending.button"),
            } } },
            on_complete = function() sf2.state.set { ending_seen = true } end,
        }
        if not accepted then sf2.log.warn("The Shattered Moon ending scene could not be shown") end
    end
end

sf2.story.on("fight_end", on_expansion_win)
sf2.story.on("raid_fight_end", on_expansion_win)

-- Presentation and custom audio are optional and do not change combat rules.
local cinematic_finishers = sf2.settings.toggle {
    id = "cinematic_finishers",
    label = sf2.text.get("setting.finisher.name"),
    description = sf2.text.get("setting.finisher.description"),
    group = sf2.text.get("setting.presentation.group"),
    default = true,
}

-- Extend the campaign's lunar identity from the start screen through combat.
-- Players can switch the full reskin off independently of combat finishers.
local moon_presentation = sf2.settings.toggle {
    id = "moon_presentation",
    label = sf2.text.get("setting.skin.name"),
    description = sf2.text.get("setting.skin.description"),
    group = sf2.text.get("setting.presentation.group"),
    default = true,
}

for _, pair in ipairs({
    { "core:ui/fullscreen/startLoading_left.img", moon_prologue_left },
    { "core:ui/fullscreen/startLoading_right.img", moon_prologue_right },
    { "core:ui/fullscreen/loading_left.img", moon_prologue_left },
    { "core:ui/fullscreen/loading_right.img", moon_prologue_right },
    { "core:ui/fullscreen/menu_loading_left.img", moon_prologue_left },
    { "core:ui/fullscreen/menu_loading_right.img", moon_prologue_right },
    { "core:ui/fullscreen/act_left.img", moon_acts_left },
    { "core:ui/fullscreen/act_right.img", moon_acts_right },
    { "core:ui/fullscreen/VS_Fon_left.img", moon_versus_left },
    { "core:ui/fullscreen/VS_Fon_right.img", moon_versus_right },
}) do
    sf2.assets.replace { target = pair[1], replacement = pair[2], setting = moon_presentation }
end
sf2.assets.replace { music = "menu", replacement = moon_theme, setting = moon_presentation }

sf2.fx.screen {
    id = "moonlit_final_blow",
    setting = cinematic_finishers,
    trigger = "final_ko",
    stages = { moon_arena, ash_arena, glass_arena, vault_arena },
    saturation = 0.58,
    tint = "#A8B9E8",
    tint_strength = 0.18,
    vignette = 0.32,
    hold = 0.25,
    duration = 0.75,
    time_scale = 0.72,
    zoom = 1.18,
    sound = { sound = moon_chime, volume = 0.72 },
}

sf2.fx.particles {
    id = "moon_shards_on_clash",
    setting = cinematic_finishers,
    stages = { moon_arena, ash_arena, glass_arena, vault_arena },
    placement = "hit",
    trigger = "clash",
    blend = "additive",
    shape = "shard",
    color = "#C8D7FF",
    end_color = "#7788CC00",
    count = 7,
    lifetime = { 0.16, 0.32 },
    size = { 3, 7 },
    speed = { 120, 340 },
    gravity = 160,
}

sf2.fx.screen {
    id = "glass_clash_sound",
    setting = cinematic_finishers,
    stages = { glass_arena },
    trigger = "clash",
    sound = { sound = glass_clash, volume = 0.55 },
    hold = 0,
    duration = 0.1,
}

sf2.log.info("The Shattered Moon three-act expansion registered")
