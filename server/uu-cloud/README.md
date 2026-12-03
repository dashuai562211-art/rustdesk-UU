# uu-cloud

rustdesk-UU 的配套小服务：在你自己的服务器上保存"快捷指令"，让每台装了 rustdesk-UU 的手机共用同一份。

- 只用 Python 标准库，不需要 pip 或 Docker。
- 只提供 HTTPS。证书是自签名的，客户端只认安装时生成的那张证书（按 SHA-256 指纹固定），不需要域名，也不需要备案。
- 每个请求都要带安装时生成的令牌。

## 安装（Ubuntu，systemd）

```bash
cd ~
git clone --depth 1 --filter=blob:none --sparse -b uu-main https://github.com/dashuai562211-art/rustdesk-UU.git
cd rustdesk-UU && git sparse-checkout set server/uu-cloud
sudo bash server/uu-cloud/install.sh <服务器公网IP>
```

装完后：

1. 在云服务器控制台的防火墙里放行 **TCP 21120**。
2. 复制脚本最后打印的那一行 `uucloud://…`，在 rustdesk-UU 里打开"快捷指令"面板 → 右上角云朵图标 → 粘贴 → 保存。每台手机都粘贴同一行。

这一行就是密码，不要发给别人。

## 更新

```bash
cd ~/rustdesk-UU && git pull && sudo bash server/uu-cloud/install.sh <服务器公网IP>
```

重新运行安装脚本只会更新程序，令牌、证书和数据都会保留。

## 常用命令

```bash
systemctl status uu-cloud          # 运行状态
journalctl -u uu-cloud -n 50       # 最近日志
sudo cat /var/lib/uu-cloud/shortcuts.json   # 当前保存的快捷指令
```

如需更换令牌：删除 `/var/lib/uu-cloud/config.json` 后重新运行安装脚本，然后在每台手机上重新粘贴新的连接串。
