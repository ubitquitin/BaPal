local M = {}

M.VAR = {
    MODE = 4688,
    HM_WAVE = -22919,
    NM_WAVE = -4506,
    GAMEAREA_MASTER = 1776,
    ROUND_TIME = 4690,
    ROLE = 1494,
    KING_KILL_CURRENCY = -22920,
    QUEEN_TICKET_BLOCK = 4840, -- change heuristic only
    QUEEN_KILLED = -4509, -- observe changes for a queen kill
    REWARD_TYPE = -4537,

    CURRENT_ATTACKER = -4519,
    CURRENT_DEFENDER = -4527,
    CURRENT_COLLECTOR = -4525,
    CURRENT_HEALER = -4526,

    HIGHSCORE_ATTACKER = 1495,
    HIGHSCORE_DEFENDER = 1496,
    HIGHSCORE_COLLECTOR = 1497,
    HIGHSCORE_HEALER = 1498
}

M.ROLE_NAMES = {
    [0] = "No Role Set",
    [1] = "Attacker",
    [2] = "Defender",
    [3] = "Collector",
    [4] = "Healer"
}

M.BA_SOURCE_SQUARES = {
    ["0,29,84"] = "wave",
    ["0,29,85"] = "queen",
    ["0,30,84"] = "king",
}

M.SECONDS_PER_GAME_TICK = 0.6
M.CALL_CHANGE_TICKS = 50
M.KING_SPAWN_TICKS = 600
M.KING_FOOD_TICKS = 36

return M