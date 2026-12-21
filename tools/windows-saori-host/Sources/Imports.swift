import Foundation

/// The x86 stdcall stub pops these arguments. On x64 the first four use registers.
enum WinAPI: String, CaseIterable {
    case AreFileApisANSI
    case InitializeSRWLock, AcquireSRWLockExclusive, TryAcquireSRWLockExclusive, ReleaseSRWLockExclusive, WakeAllConditionVariable
    case GetConsoleOutputCP, GetCurrentThread, GetProcessHeap, IsDebuggerPresent, GetCommandLineW, GetCommandLineA,
         GetVersion, GetCurrentProcess, GetCurrentThreadId, GetTickCount, GetACP, GetUserDefaultLCID, GetLastError,
         TlsAlloc,
         GetEnvironmentStrings, GetEnvironmentStringsW, GetCurrentProcessId, IsThreadAFiber, GetOEMCP
    case QueryPerformanceFrequency, SetEndOfFile, GetTimeZoneInformation, GetFileAttributesW, FindClose, CloseHandle,
         FlushFileBuffers, RtlNtStatusToDosError, GetSystemTimeAsFileTime, GetLocalTime,
         QueryPerformanceCounter, IsProcessorFeaturePresent, EncodePointer, InitializeSListHead, InterlockedFlushSList,
         FlsAlloc, GetModuleHandleW, FreeLibrary, GlobalFree, GlobalLock, HeapDestroy, GetModuleHandleA, GetStartupInfoA,
         GetVersionExA, SetUnhandledExceptionFilter, IsValidCodePage, SetLastError, TlsFree, TlsGetValue,
         InitializeCriticalSection, EnterCriticalSection, InterlockedIncrement, InterlockedDecrement, GetStdHandle,
         GetFileType, SetHandleCount, FreeEnvironmentStringsA, GetSystemTimePreciseAsFileTime, DecodePointer, LoadLibraryA,
         LeaveCriticalSection, DeleteCriticalSection, FreeEnvironmentStringsW, FlsGetValue, FlsFree, GetStartupInfoW,
         WakeByAddressSingle, WakeByAddressAll
    case InitializeCriticalSectionAndSpinCount, CreateDirectoryW, GetFileSizeEx, FileTimeToSystemTime, SystemTimeToFileTime,
         FindFirstFileW, FindNextFileW, GetCurrentDirectoryW, GetConsoleMode, GetFileInformationByHandle, GetFileSize,
         ProcessPrng, GlobalAlloc,
         GetProcAddress, GetCPInfo, IsValidLocale, TlsSetValue, InterlockedExchange, FindWindowA, SystemFunction036,
         FlsSetValue, EnumSystemLocalesA
    case GetFileAttributesExW, SystemTimeToTzSpecificLocalTime, GetModuleFileNameW, GetEnvironmentVariableW,
         GetModuleHandleExW, InitializeCriticalSectionEx, LoadLibraryExA, LoadLibraryExW,
         HeapAlloc, HeapFree, HeapSize, HeapCreate, VirtualFree, GetModuleFileNameA, GetEnvironmentVariableA
    case SetFilePointerEx, VirtualProtect, GetFullPathNameW, SetFileInformationByHandle, BCryptGenRandom, HeapReAlloc,
         VirtualAlloc,
         GetLocaleInfoA, GetLocaleInfoW, GetStringTypeW
    case WriteFile, ReadFile, GetStringTypeA
    case FindFirstFileExW, CopyFileExW, LCMapStringW, LCMapStringA, MultiByteToWideChar
    case FormatMessageW, CreateFileW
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
        case .AreFileApisANSI: 0
        case .InitializeSRWLock, .AcquireSRWLockExclusive, .TryAcquireSRWLockExclusive, .ReleaseSRWLockExclusive, .WakeAllConditionVariable: 1
        case .GetConsoleOutputCP, .GetCurrentThread, .GetProcessHeap, .IsDebuggerPresent, .GetCommandLineW,
             .GetCommandLineA,
             .GetVersion, .GetCurrentProcess, .GetCurrentThreadId, .GetTickCount, .GetACP, .GetUserDefaultLCID,
             .GetLastError,
             .TlsAlloc, .GetEnvironmentStrings, .GetEnvironmentStringsW, .GetCurrentProcessId, .IsThreadAFiber, .GetOEMCP: 0
        case .QueryPerformanceFrequency, .SetEndOfFile, .GetTimeZoneInformation, .GetFileAttributesW, .FindClose,
             .CloseHandle, .FlushFileBuffers, .RtlNtStatusToDosError, .GetSystemTimeAsFileTime, .GetLocalTime,
             .QueryPerformanceCounter, .IsProcessorFeaturePresent, .EncodePointer, .InitializeSListHead,
             .InterlockedFlushSList, .FlsAlloc, .GetModuleHandleW, .FreeLibrary, .GlobalFree, .GlobalLock, .HeapDestroy,
             .GetModuleHandleA, .GetStartupInfoA, .GetVersionExA, .SetUnhandledExceptionFilter, .IsValidCodePage,
             .SetLastError, .TlsFree, .TlsGetValue, .InitializeCriticalSection, .EnterCriticalSection,
             .InterlockedIncrement,
             .InterlockedDecrement, .GetStdHandle, .GetFileType, .SetHandleCount, .FreeEnvironmentStringsA,
             .GetSystemTimePreciseAsFileTime, .DecodePointer, .LoadLibraryA, .LeaveCriticalSection, .DeleteCriticalSection,
             .FreeEnvironmentStringsW, .FlsGetValue, .FlsFree, .GetStartupInfoW, .WakeByAddressSingle, .WakeByAddressAll: 1
        case .InitializeCriticalSectionAndSpinCount, .CreateDirectoryW, .GetFileSizeEx, .FileTimeToSystemTime,
             .SystemTimeToFileTime, .FindFirstFileW, .FindNextFileW, .GetCurrentDirectoryW, .GetConsoleMode,
             .GetFileInformationByHandle, .GetFileSize, .ProcessPrng, .GlobalAlloc,
             .GetProcAddress, .GetCPInfo, .IsValidLocale, .TlsSetValue, .InterlockedExchange, .FindWindowA,
             .SystemFunction036, .FlsSetValue, .EnumSystemLocalesA: 2
        case .GetFileAttributesExW, .SystemTimeToTzSpecificLocalTime, .GetModuleFileNameW, .GetEnvironmentVariableW,
             .GetModuleHandleExW, .InitializeCriticalSectionEx,
             .LoadLibraryExA, .LoadLibraryExW, .HeapAlloc, .HeapFree, .HeapSize, .HeapCreate, .VirtualFree, .GetModuleFileNameA,
             .GetEnvironmentVariableA: 3
        case .SetFilePointerEx, .VirtualProtect, .GetFullPathNameW, .SetFileInformationByHandle, .BCryptGenRandom,
             .HeapReAlloc, .VirtualAlloc,
             .GetLocaleInfoA, .GetLocaleInfoW, .GetStringTypeW: 4
        case .WriteFile, .ReadFile, .GetStringTypeA: 5
        case .FindFirstFileExW, .CopyFileExW, .LCMapStringW, .LCMapStringA, .MultiByteToWideChar: 6
        case .FormatMessageW, .CreateFileW: 7
        case .WideCharToMultiByte: 8
        case .NtWriteFile, .NtReadFile: 9
        }
    }
}
