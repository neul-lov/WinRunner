/* An owner drawn menu bar whose size is asked for right after it changed: Wine 11.23 stopped here with
 * "BUG: holding USER lock" (seen in MPC-HC). Prints 0 BAD when it is right. */
#include <windows.h>
#include <stdio.h>
static int measured;
static LRESULT CALLBACK proc(HWND h,UINT m,WPARAM w,LPARAM l){
    if(m==WM_MEASUREITEM){MEASUREITEMSTRUCT*i=(void*)l;i->itemWidth=60;i->itemHeight=20;measured++;SendMessageW(h,WM_NULL,0,0);return 1;}
    if(m==WM_DRAWITEM) return 1;
    return DefWindowProcW(h,m,w,l);}
int main(void){
    WNDCLASSW c={.lpfnWndProc=proc,.lpszClassName=L"ownmenu"};RegisterClassW(&c);HMENU menu=CreateMenu();
    AppendMenuW(menu,MF_OWNERDRAW,1,L"a");AppendMenuW(menu,MF_OWNERDRAW,2,L"b");
    HWND h=CreateWindowW(L"ownmenu",L"ownmenu",WS_OVERLAPPEDWINDOW,100,100,400,300,0,menu,0,0);int bad=0;RECT r={0};
    AppendMenuW(menu,MF_OWNERDRAW,3,L"c");
    if(!GetMenuItemRect(h,menu,2,&r)||r.right<=r.left) bad++;
    printf("rect %ld,%ld-%ld,%ld measured %d\n",r.left,r.top,r.right,r.bottom,measured);
    AppendMenuW(menu,MF_OWNERDRAW,4,L"d");
    POINT p={r.left+5,r.top+5};int at=MenuItemFromPoint(h,menu,p);if(at!=2)bad++;
    printf("item %d (want 2) measured %d\n%d BAD\n",at,measured,bad);return bad;}
