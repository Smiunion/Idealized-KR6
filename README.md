# Best Illiana and Bolin

《王国保卫战 6：新启程》的伊莉安娜与博林自动控制插件。通过游戏自带的 Lua 自定义脚本入口加载。

当前版本：**1.16.0**。适配 **Windows Steam 版 1.01.008**；其他版本尚未验证。

## 功能

- 伊莉安娜默认骑龙悬停，保留原版骑乘攻击与“快乐飞行”效果。
- 标记球实际出弹后自动取消后摇，不受 F7 或托管连招状态限制；技能调度仍比较连发、龙息与飞行收益。
- 自动施法选择近战不接敌的落点；敌人将靠近时结束连发并准备起飞。
- 龙息期间可重新指定位置：人物先移动，龙喷完后再接人。
- 博林默认零位移走 A；速射最后一发生成后取消收招，插件移动静音。
- 头像上方使用原版技能图标，无文字或悬停提示；支持四英雄及独立剧情英雄头像。

## 安装

1. 下载 Release 的 `Best-Illiana-and-Bolin-v1.16.0.zip` 并解压。
2. 将其中的 `mods` 文件夹合并到游戏目录，与 `Kingdom Rush Genesis.exe` 同级。
3. 在 Steam 库中右键游戏 → **属性 → 常规 → 启动选项**，添加以下参数。已有其他参数时保留它们。

```text
-custom_script mods.illiana_patrol.main
```

以后直接点击 Steam 的“开始游戏”。不需要 CMD、PowerShell 启动脚本、Python 或额外运行库。

全屏与分辨率使用游戏自身设置。旧版 `Play-Illiana-Patrol.cmd` 和 `mods/illiana_patrol/assets` 不再使用，升级后可删除。

安装后的目录结构：

```text
Kingdom Rush Genesis/
├── Kingdom Rush Genesis.exe
└── mods/
    └── illiana_patrol/
        ├── main.lua
        ├── config.lua
        └── ...
```

## 操作

| 操作 | 效果 |
| --- | --- |
| 正常选择伊莉安娜后点击道路 | 飞到指定位置并悬停 |
| V 选择伊莉安娜后点击道路 | 落地驻留、施法；脱战空闲时按原版规则回血 |
| F7 / 左键喷火图标 | 切换自动落地技能调度，默认关闭 |
| F6 / 右键博林连射图标 | 切换“仅速射”，金色双箭头角标表示开启 |
| 左键博林连射图标 | 开关博林自动控制，默认开启 |

F6 关闭时允许烟雾弹和速射；开启时只允许速射。两种模式都拦截地雷。已进入原版不可中断前摇的烟雾弹仍会完成一次。

自动落地先排除预计会进入近战接敌范围的点，再比较输出收益与安全距离。候选包含道路边缘和前后位置；没有合格落点就继续悬停。连发期间每 0.25 秒复查，敌人将靠近时停止追加技能，当前原版动作结束后起飞。V 手动指定的地面驻留不被自动移动。远程攻击仍可能命中，已开始的龙息保留原版执行；不保证全局最高 DPS。

标记后摇取消默认开启，独立于 F7、V 和托管连招。原版自行施放的地面标记同样生效；F7 只控制是否自动落地施法。利用原版出球后中断漏结算冷却的行为，不伪造子弹或重置已有冷却。原版出球前摇保留，人物不需要反复移动；取消的施法后摇不会补发技能经验。`mods/illiana_patrol/config.lua` 中设 `mark_repeat_enabled = false` 可关闭。

完整技能算法、回血规则和实现说明见 [插件说明](mods/illiana_patrol/README.md)。

## 停用与卸载

退出游戏，先从 Steam 启动选项移除 `-custom_script mods.illiana_patrol.main`，再删除 `mods/illiana_patrol`。不要先删目录而保留加载参数。

插件不替换游戏 EXE、DLL、资源包或存档。它在游戏进程内包装 Lua 更新与动作函数，直接操作英雄状态，不模拟系统鼠标点击。

## 开发与构建

构建 Release 只需要 Python 3.10 或更高版本，全部依赖来自标准库：

```powershell
python -X utf8 modding/package_plugin.py
```

产物和 SHA-256 校验文件位于 `dist`。打包采用文件白名单和固定 ZIP 时间戳，不包含测试夹具、原版游戏代码或图片。

原生回归需要本机已安装游戏以及与 `lua51.dll` 位数一致的 Python。在仓库根目录执行，替换游戏安装路径：

```powershell
python -X utf8 modding/run_lua_tests.py --game-dir "D:\SteamLibrary\steamapps\common\Kingdom Rush Genesis" --all
```

也可在命令中指定单个测试，例如 `modding/tests/portrait_ui.lua`，并省略 `--all`。运行器从本机安装包提取必要夹具到被忽略的 `modding/originals` 和 `modding/scratch`；日志位于 `modding/scratch/test-results.log`。不会启动游戏窗口。

自动回归验证脚本、原版协程和图标布局，不代替实机关卡验证。

## 许可证与素材

插件源码使用 [MIT License](LICENSE)。游戏代码与美术不包含在本仓库中；技能图标运行时读取本机游戏图集，相关权利归原权利人所有。本项目为非官方插件。
