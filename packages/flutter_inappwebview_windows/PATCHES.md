# 本地补丁说明

本目录是 pub.dev 上 [`flutter_inappwebview_windows`](https://pub.dev/packages/flutter_inappwebview_windows)
0.6.0 源码的本地副本，被 `simple_live_app` 通过 `dependency_overrides` 使用，
用于修复 Windows 进程退出时的系统快速异常检测失败（fail-fast）。

## 问题原因

上游在 `InAppWebViewManager` 中使用静态智能指针持有进程级 WinRT/Composition
资源，包括 `ICompositor`、`IDispatcherQueueController`、`GraphicsContext` 和
`RoHelper`。

进程正常退出时，CRT 会执行这些静态对象的析构函数。此时
`coremessaging.dll`、`dcomp.dll` 等系统组件已经开始卸载，析构函数仍调用
`Release()` / `RoUninitialize()`，导致 `KERNELBASE!RaiseFailFastException`。
Windows 随后显示：

```text
simple_live_app.exe - 快速异常检测失败
发生了快速异常检测失败。将不会调用异常处理程序，并且进程将立即终止。
```

## 与上游 0.6.0 的差异

仅修改以下文件：

- `windows/in_app_webview/in_app_webview_manager.h`
- `windows/in_app_webview/in_app_webview_manager.cpp`

改动内容：

1. 将 `rohelper_`、`dispatcher_queue_controller_`、`graphics_context_`、
   `compositor_` 四个静态智能指针改为裸指针，不再注册会触发 WinRT 释放的
   静态析构回调；这些进程级资源由操作系统在进程结束时统一回收。
2. 记录 `InAppWebViewManager` 实例数量。最后一个实例析构时，仅清空缓存指针并
   调用 `ShutdownQueueAsync()`，不再在退出阶段释放控制器和异步操作。
3. `compositor()` 访问器通过 `copy_from()` 返回新的引用计数，保持调用方原有的
   所有权语义。
4. `GraphicsContext`、`RoHelper` 与 compositor 改为进程生命周期分配，避免在
   `DLL_PROCESS_DETACH` 阶段进入已经卸载的 WinRT DLL。

该实现与上游修复
[`pichillilorenzo/flutter_inappwebview#2965`](https://github.com/pichillilorenzo/flutter_inappwebview/pull/2965)
的思路一致。

## 升级注意

升级 `flutter_inappwebview` 或其 Windows 平台实现时，应先确认上游是否已经合入
同等修复。若上游已修复，可以删除本目录并移除 `simple_live_app/pubspec.yaml`
中的对应 `dependency_overrides`；否则需要把上述改动重新移植到新版本。
