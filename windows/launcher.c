#define WIN32_LEAN_AND_MEAN
#include <windows.h>
#include <shellapi.h>
#include <wchar.h>
typedef int (__cdecl *PythonMain)(int, wchar_t **);
int WINAPI wWinMain(HINSTANCE hi,HINSTANCE prev, PWSTR tail, int show){
    wchar_t exe[4096],root[4096];
    DWORD n=GetModuleFileNameW(NULL,exe,4096);
    int count;
    wchar_t **in=CommandLineToArgvW(GetCommandLineW(),&count);
    if(!n || n>=4070 || !in) return 2;
    wcscpy(root,exe);
    *wcsrchr(root,L'\\')=0;
    if(!SetCurrentDirectoryW(root)) goto missing;
    SetDllDirectoryW(L"");
    wcscat(root,L"\\python311.dll");
    HMODULE py=LoadLibraryExW(root,NULL,LOAD_WITH_ALTERED_SEARCH_PATH);
    if(!py) goto missing;
    PythonMain run=(PythonMain)GetProcAddress(py,"Py_Main");
    if(!run) goto missing;
    wchar_t **args=calloc(count+3,sizeof(wchar_t*));
    if(!args)return 2;
    args[0]=exe; args[1]=L"-B"; args[2]=L"app\\main.py";
    for(int i=1;i<count;i++)args[2+i]=in[i];
    return run(count+2,args);
missing:
    MessageBoxW(NULL,L"无法启动，请重新安装晴雨二号。",L"晴雨二号",MB_ICONERROR);
    return 1;
}
