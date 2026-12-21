/* SPDX-License-Identifier: GPL-3.0-or-later */
#ifndef CHORDREADER_JOIN_PARTS_H
#define CHORDREADER_JOIN_PARTS_H
#include <lua.h>
#include <lauxlib.h>

/* Lua 5.4 concatenates a stack of strings straight into the destination.
 * Limit the extra stack slots and let the caller use table.concat if full. */
static int join_parts(lua_State *L) {
    luaL_checktype(L, 1, LUA_TTABLE);
    size_t count = lua_rawlen(L, 1);
    if (count > 8192 || !lua_checkstack(L, (int)count + 1)) return 0;
    for (size_t i = 1; i <= count; ++i) {
        if (lua_rawgeti(L, 1, (lua_Integer)i) != LUA_TSTRING)
            return luaL_error(L, "Invalid serialized field");
    }
    lua_concat(L, (int)count);
    return 1;
}
#endif
