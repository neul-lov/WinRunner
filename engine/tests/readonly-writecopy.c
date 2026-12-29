/* A read-only file view must accept PAGE_WRITECOPY, and writes must not reach the file or other views. */
#include <windows.h>
#include <stdio.h>
#include <string.h>
int main(void)
{
    char path[MAX_PATH], buf[8192]; DWORD n, old = 0, i; int bad = 0;
    GetTempPathA( MAX_PATH, path ); strcat( path, "wc.bin" );
    memset( buf, 'a', sizeof(buf) );
    HANDLE f = CreateFileA( path, GENERIC_READ|GENERIC_WRITE, 7, 0, CREATE_ALWAYS, FILE_FLAG_DELETE_ON_CLOSE, 0 );
    WriteFile( f, buf, sizeof(buf), &n, 0 );
    HANDLE m = CreateFileMappingA( f, 0, PAGE_READONLY, 0, 0, 0 );
    char *v = MapViewOfFile( m, FILE_MAP_READ, 0, 0, 0 ), *v2 = MapViewOfFile( m, FILE_MAP_READ, 0, 0, 0 );
#define ok(c) do { if (!(c)) { bad++; printf( "FAILED line %d: %s (error %lu)\n", __LINE__, #c, GetLastError() ); } } while (0)
    ok( v && v2 );
    ok( VirtualProtect( v + 4096, 4096, PAGE_WRITECOPY, &old ) );
    ok( old == PAGE_READONLY );
    if (!bad) { v[4096] = 'b'; ok( v[4096] == 'b' ); ok( v[4097] == 'a' ); ok( v[0] == 'a' ); ok( v2[4096] == 'a' ); }
    SetFilePointer( f, 4096, 0, 0 ); ReadFile( f, buf, 1, &n, 0 ); ok( buf[0] == 'a' );
    ok( VirtualProtect( v + 4096, 4096, PAGE_READONLY, &old ) );
    ok( bad || v[4096] == 'b' );
    ok( VirtualProtect( v + 4096, 4096, PAGE_WRITECOPY, &old ) );
    if (!bad) { v[4098] = 'c'; ok( v[4096] == 'b' && v[4098] == 'c' ); }
    puts( bad ? "bad" : "ok" ); return bad;
}
