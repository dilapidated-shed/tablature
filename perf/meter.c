/* SPDX-License-Identifier: GPL-3.0-or-later
 * Host only. Run the same comparison as the Android binding, and track
 * requested Lua bytes, including reallocations between callback samples. */
#include "lua.h"
#include <stdlib.h>
#include "lauxlib.h"
#include "../android-native/library-match.h"
#include "../android-native/join-parts.h"
static lua_Alloc underlying;
static void *context;
static size_t live,high;
static void *meter(void *unused, void *p, size_t old, size_t size) {
    (void)unused;
    void *next=underlying(context,p,old,size);
    if (next || !size) {
        live=live-(p ? old : 0)+size;
        if (live>high) high=live;
    }
    return next;
}
static int peak(lua_State *L) {
    lua_pushinteger(L,high);
    high=live;
    return 1;
}
static int disk(lua_State *L) {
    FILE *file=((luaL_Stream *)luaL_checkudata(L,1,LUA_FILEHANDLE))->f;
    if (fseek(file,0,SEEK_SET)) return luaL_error(L,"seek");
    if (!lua_isnoneornil(L,2)) {
        size_t size;
        const char *text=luaL_checklstring(L,2,&size);
        lua_pushboolean(L,library_matches_stream(file,text,size));
    } else {
        if (fseek(file,0,SEEK_END)) return luaL_error(L,"seek");
        long n=ftell(file);
        if (n<0 || fseek(file,0,SEEK_SET)) return luaL_error(L,"size");
        char *copy=malloc(n+1);
        if (!copy || fread(copy,1,n,file)!=(size_t)n) return luaL_error(L,"read");
        copy[n]=0;
        lua_pushstring(L,copy);
        free(copy);
    }
    return 1;
}
int luaopen_meter(lua_State *L) {
    live=high=1024*lua_gc(L,LUA_GCCOUNT)+lua_gc(L,LUA_GCCOUNTB);
    underlying=lua_getallocf(L,&context);
    lua_setallocf(L,meter,NULL);
    lua_pushcfunction(L,peak);
    lua_pushcfunction(L,disk);
    lua_pushcfunction(L,join_parts);
    return 3;
}
