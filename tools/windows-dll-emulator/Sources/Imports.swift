import Foundation

/// The x86 stdcall stub pops these arguments. On x64 the first four use registers.
enum WinAPI: String, CaseIterable {
    case GetUserDefaultLangID
    case GetSystemTime, GlobalUnlock, LockResource, IsWindow, TryEnterCriticalSection, RemoveVectoredExceptionHandler
    case AddVectoredExceptionHandler, FindWindowW, SizeofResource, LoadResource
    case InterlockedCompareExchange, FindResourceA, OpenFileMappingA, OpenFileMappingW
    case EnumDisplayMonitors
    case RegisterClassExW, RegisterClassExA, DestroyWindow
    case UnregisterClassA, UnregisterClassW
    case CreateWindowExW, CreateWindowExA
    case EqualRect, MoveFileA, MoveFileW
    case DeleteFileW
    case MoveFileExW, CopyFileW, CopyFileA

    case FileTimeToLocalFileTime, LocalFileTimeToFileTime
    case InitializeConditionVariable, CreateEventA, CreateEventW, WaitForSingleObjectEx, SwitchToThread
    case SetEvent, ResetEvent
    case WaitForSingleObject, IsDBCSLeadByteEx
    case DuplicateHandle
    case SetThreadPriority, Sleep, SleepConditionVariableCS, WakeConditionVariable, RaiseException, GetThreadPriority, OutputDebugStringA
    case AreFileApisANSI
    case InitializeSRWLock, AcquireSRWLockExclusive, TryAcquireSRWLockExclusive, ReleaseSRWLockExclusive, WakeAllConditionVariable
    case GetConsoleOutputCP, GetCurrentThread, GetProcessHeap, IsDebuggerPresent, GetCommandLineW, GetCommandLineA,
         GetVersion, GetCurrentProcess, GetCurrentThreadId, GetTickCount, GetACP, GetSystemDefaultLangID, GetUserDefaultLCID, GetLastError,
         TlsAlloc,
         GetEnvironmentStrings, GetEnvironmentStringsW, GetCurrentProcessId, IsThreadAFiber, GetOEMCP
    case SetThreadLocale, DeleteFileA, GlobalMemoryStatus, GetSystemInfo, QueryPerformanceFrequency, SetEndOfFile, GetTimeZoneInformation, GetFileAttributesA, GetFileAttributesW, FindClose, CloseHandle,
         FlushFileBuffers, RtlNtStatusToDosError, GetSystemTimeAsFileTime, GetLocalTime,
         QueryPerformanceCounter, IsProcessorFeaturePresent, EncodePointer, DisableThreadLibraryCalls, InitializeSListHead, InterlockedFlushSList,
         FlsAlloc, GetModuleHandleW, FreeLibrary, GlobalFree, GlobalLock, HeapDestroy, GetModuleHandleA, GetStartupInfoA,
         GetVersionExA, SetUnhandledExceptionFilter, IsValidCodePage, SetLastError, TlsFree, TlsGetValue,
         InitializeCriticalSection, EnterCriticalSection, InterlockedIncrement, InterlockedDecrement, GetStdHandle,
         GetFileType, SetHandleCount, FreeEnvironmentStringsA, GetSystemTimePreciseAsFileTime, DecodePointer, LoadLibraryW, LoadLibraryA,
         LeaveCriticalSection, DeleteCriticalSection, FreeEnvironmentStringsW, FlsGetValue, FlsFree, GetStartupInfoW,
         WakeByAddressSingle, WakeByAddressAll
    case InitializeCriticalSectionAndSpinCount, CreateDirectoryA, CreateDirectoryW, GetFileSizeEx, FileTimeToSystemTime, SystemTimeToFileTime,
         FindFirstFileA, FindNextFileA, FindFirstFileW, FindNextFileW, GetCurrentDirectoryA, GetCurrentDirectoryW, GetConsoleMode, GetFileInformationByHandle, GetFileSize,
         ProcessPrng, GlobalAlloc,
         GetProcAddress, GetCPInfo, IsValidLocale, TlsSetValue, InterlockedExchange, FindWindowA, SystemFunction036,
         FlsSetValue, EnumSystemLocalesA
    case VirtualQuery, GetFileAttributesExW, SystemTimeToTzSpecificLocalTime, GetModuleFileNameW, GetEnvironmentVariableW,
         GetModuleHandleExW, InitializeCriticalSectionEx, LoadLibraryExA, LoadLibraryExW,
         HeapAlloc, HeapFree, HeapSize, HeapCreate, VirtualFree, GetModuleFileNameA, GetEnvironmentVariableA
    case SetFilePointerEx, VirtualProtect, SetFilePointer, GetFullPathNameA, GetFullPathNameW, SetFileInformationByHandle, BCryptGenRandom, HeapReAlloc,
         VirtualAlloc,
         GetLocaleInfoA, GetLocaleInfoW, GetStringTypeW
    case WriteFile, ReadFile, GetStringTypeA
    case FindFirstFileExW, CopyFileExW, LCMapStringW, LCMapStringA, MultiByteToWideChar
    case FormatMessageA, FormatMessageW, CreateFileA, CreateFileW
    case WideCharToMultiByte
    case NtWriteFile, NtReadFile

    func slotCount(wide: Bool) -> Int {
        if !wide, self == .SetFilePointerEx {
            return 5
        }
        return argumentCount
    }

    private var argumentCount: Int {
        switch self {
        case .GetUserDefaultLangID: 0
        case .GetSystemTime, .GlobalUnlock, .LockResource, .IsWindow, .TryEnterCriticalSection, .RemoveVectoredExceptionHandler: 1
        case .AddVectoredExceptionHandler, .FindWindowW, .SizeofResource, .LoadResource: 2
        case .InterlockedCompareExchange, .FindResourceA, .OpenFileMappingA, .OpenFileMappingW: 3
        case .EnumDisplayMonitors: 4
        case .RegisterClassExW, .RegisterClassExA, .DestroyWindow: 1
        case .UnregisterClassA, .UnregisterClassW: 2
        case .CreateWindowExW, .CreateWindowExA: 12
        case .EqualRect, .MoveFileA, .MoveFileW: 2
        case .DeleteFileW: 1
        case .MoveFileExW, .CopyFileW, .CopyFileA: 3
        case .FileTimeToLocalFileTime, .LocalFileTimeToFileTime: 2
        case .CreateEventA, .CreateEventW: 4
        case .WaitForSingleObjectEx: 3
        case .SwitchToThread: 0
        case .InitializeConditionVariable, .SetEvent, .ResetEvent: 1
        case .WaitForSingleObject, .IsDBCSLeadByteEx: 2
        case .DuplicateHandle: 7
        case .SetThreadPriority: 2
        case .SleepConditionVariableCS: 3
        case .RaiseException: 4
        case .Sleep, .WakeConditionVariable, .GetThreadPriority, .OutputDebugStringA: 1
        case .AreFileApisANSI: 0
        case .InitializeSRWLock, .AcquireSRWLockExclusive, .TryAcquireSRWLockExclusive, .ReleaseSRWLockExclusive, .WakeAllConditionVariable: 1
        case .GetConsoleOutputCP, .GetCurrentThread, .GetProcessHeap, .IsDebuggerPresent, .GetCommandLineW,
             .GetCommandLineA,
             .GetVersion, .GetCurrentProcess, .GetCurrentThreadId, .GetTickCount, .GetACP, .GetSystemDefaultLangID, .GetUserDefaultLCID,
             .GetLastError,
             .TlsAlloc, .GetEnvironmentStrings, .GetEnvironmentStringsW, .GetCurrentProcessId, .IsThreadAFiber, .GetOEMCP: 0
        case .SetThreadLocale, .DeleteFileA, .GlobalMemoryStatus, .GetSystemInfo, .QueryPerformanceFrequency, .SetEndOfFile, .GetTimeZoneInformation, .GetFileAttributesA, .GetFileAttributesW, .FindClose,
             .CloseHandle, .FlushFileBuffers, .RtlNtStatusToDosError, .GetSystemTimeAsFileTime, .GetLocalTime,
             .QueryPerformanceCounter, .IsProcessorFeaturePresent, .EncodePointer, .DisableThreadLibraryCalls, .InitializeSListHead,
             .InterlockedFlushSList, .FlsAlloc, .GetModuleHandleW, .FreeLibrary, .GlobalFree, .GlobalLock, .HeapDestroy,
             .GetModuleHandleA, .GetStartupInfoA, .GetVersionExA, .SetUnhandledExceptionFilter, .IsValidCodePage,
             .SetLastError, .TlsFree, .TlsGetValue, .InitializeCriticalSection, .EnterCriticalSection,
             .InterlockedIncrement,
             .InterlockedDecrement, .GetStdHandle, .GetFileType, .SetHandleCount, .FreeEnvironmentStringsA,
             .GetSystemTimePreciseAsFileTime, .DecodePointer, .LoadLibraryW, .LoadLibraryA, .LeaveCriticalSection, .DeleteCriticalSection,
             .FreeEnvironmentStringsW, .FlsGetValue, .FlsFree, .GetStartupInfoW, .WakeByAddressSingle, .WakeByAddressAll: 1
        case .InitializeCriticalSectionAndSpinCount, .CreateDirectoryA, .CreateDirectoryW, .GetFileSizeEx, .FileTimeToSystemTime,
             .SystemTimeToFileTime, .FindFirstFileA, .FindNextFileA, .FindFirstFileW, .FindNextFileW, .GetCurrentDirectoryA, .GetCurrentDirectoryW, .GetConsoleMode,
             .GetFileInformationByHandle, .GetFileSize, .ProcessPrng, .GlobalAlloc,
             .GetProcAddress, .GetCPInfo, .IsValidLocale, .TlsSetValue, .InterlockedExchange, .FindWindowA,
             .SystemFunction036, .FlsSetValue, .EnumSystemLocalesA: 2
        case .VirtualQuery, .GetFileAttributesExW, .SystemTimeToTzSpecificLocalTime, .GetModuleFileNameW, .GetEnvironmentVariableW,
             .GetModuleHandleExW, .InitializeCriticalSectionEx,
             .LoadLibraryExA, .LoadLibraryExW, .HeapAlloc, .HeapFree, .HeapSize, .HeapCreate, .VirtualFree, .GetModuleFileNameA,
             .GetEnvironmentVariableA: 3
        case .SetFilePointerEx, .VirtualProtect, .SetFilePointer, .GetFullPathNameA, .GetFullPathNameW, .SetFileInformationByHandle, .BCryptGenRandom,
             .HeapReAlloc, .VirtualAlloc,
             .GetLocaleInfoA, .GetLocaleInfoW, .GetStringTypeW: 4
        case .WriteFile, .ReadFile, .GetStringTypeA: 5
        case .FindFirstFileExW, .CopyFileExW, .LCMapStringW, .LCMapStringA, .MultiByteToWideChar: 6
        case .FormatMessageA, .FormatMessageW, .CreateFileA, .CreateFileW: 7
        case .WideCharToMultiByte: 8
        case .NtWriteFile, .NtReadFile: 9
        }
    }
}
