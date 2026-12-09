# Reports file grants under a macOS-native app dir that are inconsistent with
# the grants on its XDG-default twins. Used by xdg-twins.bats.
#
# Usage: awk -f xdg_twins.awk <profile.sb>...
#   Pass every profile in policy assembly order. Rules are evaluated as if
#   all profiles were assembled into one policy, with later rules winning.
#
# Twins (macOS-native dir -> XDG-default dirs), as resolved by platformdirs
# and similar libraries when XDG_* are set to their defaults:
#   ~/Library/Application Support/<app>  ->  ~/.config/<app>, ~/.local/share/<app>
#
# For every <app> with a home-* grant under a macOS-native dir, and for every
# path P granted under that <app> in either layout, compares the access to P
# in each layout. When P is granted with home-subpath or home-prefix, also
# compares the access to a child of P, shown as P/*. Access is shown as two
# letters: r = file-read-data, w = file-write-data, or - when denied.
#
# Output, one line per violation, starting with the macOS path:
#   <macOS path>: macOS <access>, <XDG path> <access> (XDG twin is broader)
#     An XDG twin allows an operation that the macOS path denies, so a rule
#     narrowing the macOS path is bypassed when XDG_* are set (#220).
#   <macOS path>: macOS <access>, XDG twins <access> (XDG twin is missing)
#     The macOS path allows an operation that no XDG twin allows, so the tool
#     may fail when XDG_* are set.
#
# Limitations:
# - Only understands home-literal, home-subpath and home-prefix filters that
#   are direct children of an allow or deny rule. regex and path-regex filters
#   are ignored. In a rule for file-* operations, a home-* filter nested inside
#   another filter (such as require-all) is reported as an error rather than
#   evaluated.
# - Exits 2 on a parse error or an unsupported construct.

BEGIN {
    n_rules = 0
    n_errors = 0

    n_bases = 1
    mac_base[1] = "/Library/Application Support"
    xdg_bases[1] = "/.config /.local/share"

    n_ops = 2
    op_name[1] = "file-read-data";  op_letter[1] = "r"
    op_name[2] = "file-write-data"; op_letter[2] = "w"

    CHILD = "/__xdg_twin_probe__"
}

FNR == 1 {
    if (depth != 0) parse_error("unbalanced parentheses at end of file")
    depth = 0
    cur_file = FILENAME
}

{
    tokenize($0)
}

END {
    if (depth != 0) parse_error("unbalanced parentheses at end of file")
    if (n_errors > 0) exit 2
    report()
}

# ------------------------------------------------------------------------------
# Parsing

function parse_error(msg) {
    printf "%s:%d: %s\n", cur_file, FNR, msg > "/dev/stderr"
    n_errors++
}

# Splits one line into tokens, ignoring ;; comments.
function tokenize(line,    i, c, n, tok, j) {
    n = length(line)
    i = 1
    while (i <= n) {
        c = substr(line, i, 1)
        if (c == ";") {
            break
        } else if (c == " " || c == "\t" || c == "\r") {
            i++
        } else if (c == "(" || c == ")") {
            on_token(c, 0)
            i++
        } else if (c == "\"" || (c == "#" && substr(line, i + 1, 1) == "\"")) {
            # String or #"regex" literal. Strings never span lines in profiles.
            if (c == "#") i++
            tok = ""
            for (j = i + 1; j <= n; j++) {
                c = substr(line, j, 1)
                if (c == "\\") {
                    tok = tok substr(line, j, 2)
                    j++
                } else if (c == "\"") {
                    break
                } else {
                    tok = tok c
                }
            }
            if (j > n) {
                parse_error("unterminated string")
                return
            }
            on_token(tok, 1)
            i = j + 1
        } else {
            tok = ""
            while (i <= n) {
                c = substr(line, i, 1)
                if (c == " " || c == "\t" || c == "\r" || c == "(" || c == ")" || c == ";" || c == "\"") break
                tok = tok c
                i++
            }
            on_token(tok, 0)
        }
    }
}

# State:
#   depth          current paren depth
#   head[d]        first atom of the form opened at depth d
#   in_rule        1 while inside a top-level (allow ...) or (deny ...)
#   rule_action    allow / deny
#   rule_ops       space-separated operations of the current rule
#   n_filters      home-* filters collected for the current rule
function on_token(tok, is_string,    d) {
    if (!is_string && tok == "(") {
        depth++
        head[depth] = ""
        want_head = 1
        return
    }
    if (!is_string && tok == ")") {
        if (depth == 0) {
            parse_error("unexpected )")
            return
        }
        if (depth == 2 && in_rule && is_home_filter(head[2]) && !filter_has_path) {
            parse_error("(" head[2] " ...) without a string argument")
        }
        if (depth == 1 && in_rule) end_rule()
        depth--
        want_head = 0
        return
    }

    if (want_head) {
        want_head = 0
        head[depth] = tok
        if (depth == 1) {
            in_rule = (tok == "allow" || tok == "deny")
            if (in_rule) {
                rule_action = tok
                rule_ops = ""
                n_filters = 0
            }
        } else if (depth == 2 && in_rule) {
            filter_has_path = 0
        } else if (depth > 2 && in_rule && is_home_filter(tok) && index(rule_ops, " file")) {
            parse_error("(" tok " ...) nested inside (" head[2] " ...) is not supported")
        }
        return
    }

    if (!in_rule) return
    if (depth == 1) {
        rule_ops = rule_ops " " tok
    } else if (depth == 2 && is_home_filter(head[2])) {
        if (!is_string || filter_has_path) {
            parse_error("(" head[2] " ...) must have exactly one string argument")
            return
        }
        filter_has_path = 1
        n_filters++
        filter_kind[n_filters] = substr(head[2], 6)
        filter_path[n_filters] = tok
    }
}

function is_home_filter(name) {
    return name == "home-literal" || name == "home-subpath" || name == "home-prefix"
}

function end_rule(    k) {
    for (k = 1; k <= n_filters; k++) {
        n_rules++
        rule_act[n_rules] = rule_action
        rule_opl[n_rules] = rule_ops " "
        rule_kind[n_rules] = filter_kind[k]
        rule_path[n_rules] = filter_path[k]
    }
    in_rule = 0
}

# ------------------------------------------------------------------------------
# Evaluation

function starts_with(s, prefix) {
    return substr(s, 1, length(prefix)) == prefix
}

function filter_matches(kind, fpath, path) {
    if (kind == "literal") return path == fpath
    if (kind == "subpath") return path == fpath || starts_with(path, fpath "/")
    return starts_with(path, fpath)  # prefix
}

function op_matches(opl, op,    parts, n, k, t) {
    if (index(opl, " " op " ")) return 1
    n = split(opl, parts, " ")
    for (k = 1; k <= n; k++) {
        t = parts[k]
        if (substr(t, length(t), 1) == "*" && starts_with(op, substr(t, 1, length(t) - 1))) return 1
    }
    return 0
}

# Returns 1 if the last matching rule allows op on path, else 0 (deny default).
function allowed(path, op,    i, result) {
    result = 0
    for (i = 1; i <= n_rules; i++) {
        if (filter_matches(rule_kind[i], rule_path[i], path) && op_matches(rule_opl[i], op)) {
            result = (rule_act[i] == "allow")
        }
    }
    return result
}

# Returns the access to path, as "rw" with "-" for each denied operation.
function access(path,    k, s) {
    s = ""
    for (k = 1; k <= n_ops; k++) s = s (allowed(path, op_name[k]) ? op_letter[k] : "-")
    return s
}

# Returns a with every operation also allowed in b.
function union_access(a, b,    k, s, ca) {
    s = ""
    for (k = 1; k <= n_ops; k++) {
        ca = substr(a, k, 1)
        s = s (ca != "-" ? ca : substr(b, k, 1))
    }
    return s
}

# Returns 1 if a allows some operation that b denies.
function exceeds(a, b,    k) {
    for (k = 1; k <= n_ops; k++) {
        if (substr(a, k, 1) != "-" && substr(b, k, 1) == "-") return 1
    }
    return 0
}

function display(path) {
    sub(CHILD "$", "/*", path)
    return "~" path
}

# ------------------------------------------------------------------------------
# Report

function report(    b, i, p, rest, app, n_x, x, k, q, rel, roots, n_roots, mac_path, mac_acc, xdg_union, xp, xa) {
    for (b = 1; b <= n_bases; b++) {
        n_x = split(xdg_bases[b], x, " ")

        # Apps with a grant under the macOS-native dir
        split("", apps)
        for (i = 1; i <= n_rules; i++) {
            p = rule_path[i]
            if (!starts_with(p, mac_base[b] "/")) continue
            rest = substr(p, length(mac_base[b]) + 2)
            app = rest
            sub(/\/.*/, "", app)
            if (app != "") apps[app] = 1
        }

        for (app in apps) {
            n_roots = 1 + n_x
            roots[1] = mac_base[b] "/" app
            for (k = 1; k <= n_x; k++) roots[1 + k] = x[k] "/" app

            # Paths granted under the app's dir in either layout, relative to it.
            # rels[rel] is 1 if granted recursively (subpath or prefix), else 0.
            split("", rels)
            rels[""] = 0
            for (i = 1; i <= n_rules; i++) {
                p = rule_path[i]
                for (k = 1; k <= n_roots; k++) {
                    if (p == roots[k] || starts_with(p, roots[k] "/")) {
                        rel = substr(p, length(roots[k]) + 1)
                        if (rule_kind[i] != "literal" || !(rel in rels)) rels[rel] = (rule_kind[i] != "literal")
                    }
                }
            }

            for (rel in rels) {
                for (q = 0; q <= rels[rel]; q++) {
                    p = rel (q ? CHILD : "")
                    mac_path = roots[1] p
                    mac_acc = access(mac_path)
                    xdg_union = "--"
                    for (k = 1; k <= n_x; k++) {
                        xp = roots[1 + k] p
                        xa = access(xp)
                        xdg_union = union_access(xdg_union, xa)
                        if (exceeds(xa, mac_acc)) {
                            printf "%s: macOS %s, %s %s (XDG twin is broader)\n", display(mac_path), mac_acc, display(xp), xa
                        }
                    }
                    if (exceeds(mac_acc, xdg_union)) {
                        printf "%s: macOS %s, XDG twins %s (XDG twin is missing)\n", display(mac_path), mac_acc, xdg_union
                    }
                }
            }
        }
    }
}
