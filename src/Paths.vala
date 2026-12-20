/*
 * SPDX-License-Identifier: GPL-3.0-or-later
 * SPDX-FileCopyrightText: 2026 Oculus Desktop
 */

namespace Strata.Paths {
    /* Where `path` is inside `home`, or "" when it is not. /home is a link to /var/home, and either may turn up. */
    public string inside (string path, string home) {
        var item = path.has_prefix ("/var/home/") ? path.substring (4) : path;
        var root = home.has_prefix ("/var/home/") ? home.substring (4) : home;
        return item.has_prefix (root + "/") ? item.substring (root.length + 1) : "";
    }
}
