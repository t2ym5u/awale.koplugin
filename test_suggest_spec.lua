-- "Suggest a move": in 1-player mode, on the human's turn, the engine's Hard
-- search marks a legal pit on the human's side, without playing it. It is
-- never offered when the game is over, against a second human or on the
-- AI's turn, and a move, Undo or a new game drops it, even one still being
-- worked out.
local DIR = debug.getinfo(1, "S").source:sub(2):match("(.*[/\\])") or "./"
package.path = DIR .. "?.lua;" .. package.path

describe("Awale suggest a move", function()
    local saved = {}
    local Screen, Board

    -- Every other module is a stub: any field is another stub, and calling
    -- one returns its last argument, so Class:extend{} returns its table
    -- and _("x") returns "x".
    local function stub()
        return setmetatable({}, {
            __index = function(t, k) local s = stub(); rawset(t, k, s); return s end,
            __call  = function(_, a, b) if b ~= nil then return b end return a end,
        })
    end
    local function stubSearcher(name)
        return function() return stub() end, name
    end

    setup(function()
        for k, v in pairs(package.loaded) do saved[k] = v end
        for _, name in ipairs{ "screen_base", "menu_helper", "i18n", "grid_widget_base",
                                "ui/uimanager" } do
            package.loaded[name] = stub()
        end
        local searchers = package.searchers or package.loaders
        searchers[#searchers + 1] = stubSearcher
        Screen = dofile(DIR .. "screen.lua")
        Board = package.loaded[DIR .. "board"]
    end)

    teardown(function()
        local searchers = package.searchers or package.loaders
        for i = #searchers, 1, -1 do
            if searchers[i] == stubSearcher then table.remove(searchers, i) end
        end
        for k in pairs(package.loaded) do
            if saved[k] == nil then package.loaded[k] = nil end
        end
        for k, v in pairs(saved) do package.loaded[k] = v end
    end)

    -- A screen on a fresh game (methods it does not define do nothing);
    -- deferred actions queue up in `pending` until run by hand, and
    -- cancelScheduled drops them as ScreenBase does.
    local function newScreen(settings)
        settings = settings or {}
        local scr = setmetatable({
            plugin = {
                getSetting  = function(_, k, d) if settings[k] == nil then return d end return settings[k] end,
                saveSetting = function(_, k, v) settings[k] = v end,
                saveState   = function() end,
            },
            board_widget = { refresh = function() end },
            pending      = {},
            schedule     = function(self, _, fn) self.pending[#self.pending + 1] = fn end,
            cancelScheduled = function(self) self.pending = {} end,
            buildLayout  = function() end,
            updateStatus = function(self, msg)
                if not msg and self.suggestion then msg = "Suggested move highlighted" end
                self.status = msg
            end,
        }, { __index = function(_, k)
            if Screen[k] ~= nil then return Screen[k] end
            -- Plain fields the screen keeps; anything else is a method that does nothing.
            if k == "suggestion" or k == "_suggest_seq"
                or k == "ai_pending" or k == "status" then return nil end
            return function() end
        end })
        scr.board = Board:new()
        scr.board:reset()
        return scr
    end

    local function runPending(scr)
        local list = scr.pending
        scr.pending = {}
        for _, fn in ipairs(list) do fn() end
    end

    it("marks a legal pit on the human's side and does not play it", function()
        for _, side in ipairs{ 1, 2 } do
            local scr = newScreen{ side = side }
            if side == 2 then
                scr.board:play(scr.board:getAIMove("easy"))  -- the AI (South) opens
            end
            assert.equals(side, scr.board.turn)
            local before = scr.board:serialize()
            scr:onSuggest()
            assert.equals("Thinking…", scr.status)
            assert.is_nil(scr.suggestion)
            runPending(scr)
            local pit = scr.suggestion
            assert.is_number(pit)
            assert.equals(side, Board.owner(pit))
            assert.is_true(scr.board:isLegal(pit))
            assert.equals(pit, scr.board_widget.suggestion)
            assert.same({ [pit] = true }, scr:_playablePits())
            assert.same(before, scr.board:serialize())
            assert.equals("Suggested move highlighted", scr.status)
        end
    end)

    it("is not offered when the game is over, against a human or on the AI's turn", function()
        local scr = newScreen{ players = 2 }
        assert.is_false(scr:canSuggest())
        scr:onSuggest()
        assert.equals(0, #scr.pending)

        scr = newScreen{ side = 2 }  -- South, the AI, opens
        assert.is_false(scr:canSuggest())

        scr = newScreen()
        scr.board.status = "over"
        assert.is_false(scr:canSuggest())
        scr:onSuggest()
        assert.equals(0, #scr.pending)
    end)

    it("is dropped by a new game and by Undo, even while being worked out", function()
        local scr = newScreen()
        scr:onSuggest()
        local stale = scr.pending[1]
        scr:onNewGame()
        assert.equals(0, #scr.pending)
        stale()   -- an action that ran anyway must not mark the new game
        assert.is_nil(scr.suggestion)

        -- One move each, then a suggestion, then Undo.
        scr:onPitTap(3)
        runPending(scr)                        -- the AI replies
        assert.equals(1, scr.board.turn)
        scr:onSuggest()
        stale = scr.pending[1]
        scr:onUndo()
        assert.equals(0, #scr.pending)
        stale()
        assert.is_nil(scr.suggestion)

        scr:onPitTap(3)
        runPending(scr)
        scr:onSuggest()
        runPending(scr)
        assert.is_number(scr.suggestion)
        scr:onUndo()
        assert.is_nil(scr.suggestion)
        assert.is_nil(scr.board_widget.suggestion)
    end)

    it("is cleared by the move played, and kept by a refused tap", function()
        local scr = newScreen()
        scr:onSuggest()
        runPending(scr)
        local pit = scr.suggestion
        scr:onPitTap(9)                 -- North's pit: refused
        assert.equals(pit, scr.suggestion)
        scr:onPitTap(pit)
        assert.is_nil(scr.suggestion)
        assert.is_nil(scr.board_widget.suggestion)
    end)
end)
