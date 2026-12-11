# embyplayer

A new Flutter project.

## 发布签名

release 安装包用一把长期保管的发布密钥签名，不用 Android 调试密钥——调试密钥每台机器各不相同，换一台机器出的包就覆盖不了已装的版本。

密钥不在仓库里（仓库是公开的），放在仓库之外，两处任选其一：

- `~/.keystores/embyplayer/`：目录可在机器之间整体搬动，内有 `embyplayer-release.jks` 和 `key.properties`
- `android/key.properties`：`storeFile` 写相对它自己的路径

找不到 `key.properties` 时 release 构建会直接报错，不会退回调试签名。密钥丢了就再也不能给已装的版本发更新，务必另存备份；口令在 `key.properties` 里。
