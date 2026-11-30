#!/usr/bin/env python3
"""Vérifie les scripts du dépôt avant leur publication."""
import argparse
import pathlib
import re
import shutil
import subprocess
import sys

RACINE = pathlib.Path(__file__).resolve().parent.parent
CHAINE = r"""(['"])((?:\\.|(?!\1)[^\\\n])*)\1"""


def bloc_manifeste(texte):
    """Le tableau du manifeste, de son accolade ouvrante à son accolade fermante."""
    m = re.search(r"^local manifest = (\{.*?^\})", texte, re.S | re.M)
    if not m:
        raise ValueError("manifeste introuvable")
    return m.group(1)


def motif_champ(cle):
    return re.compile(r"^  " + cle + r"\s*=\s*" + CHAINE, re.M)


def lire(texte):
    """Identifiant, version, auteur et autorisations d'un script."""
    bloc = bloc_manifeste(texte)
    infos = {}
    for cle in ("id", "version", "author"):
        m = motif_champ(cle).search(bloc)
        if not m:
            raise ValueError("champ « %s » introuvable dans le manifeste" % cle)
        infos[cle] = m.group(2)
    p = re.search(r"^  permissions\s*=\s*\{([^}]*)\}", bloc, re.M)
    infos["permissions"] = {v for _, v in re.findall(CHAINE, p.group(1))} if p else set()
    return infos


def nombres(version):
    return [int(n) for n in re.findall(r"\d+", version)[:8]]


def comparer(a, b):
    """Compare deux versions comme SandFly : nombre par nombre."""
    x, y = nombres(a), nombres(b)
    taille = max(len(x), len(y))
    x += [0] * (taille - len(x))
    y += [0] * (taille - len(y))
    return (x > y) - (x < y)


def git(*args):
    return subprocess.run(["git", *args], cwd=RACINE, capture_output=True,
                          text=True, encoding="utf-8", errors="replace")


def controle_lua():
    """Une fonction qui contrôle la syntaxe Lua, ou None si rien ne permet de le faire."""
    try:
        try:
            from lupa import lua54 as lupa
        except ImportError:
            import lupa
        lua = lupa.LuaRuntime()
        compiler = lua.eval("function(s) local f, e = load(s) return e end")
        evaluer = lua.eval("function(s) local ok, e = pcall(function() "
                           "assert(load('return ' .. s, 'manifest', 't', {}))() end) "
                           "if not ok then return tostring(e) end end")

        def avec_lupa(fichier, texte):
            e = compiler(texte)
            if e:
                return ["erreur de syntaxe Lua : " + e]
            # Le manifeste ne contient que des valeurs simples : il est évalué sans rien autour.
            e = evaluer(bloc_manifeste(texte))
            return ["manifeste illisible : " + e] if e else []
        return avec_lupa
    except ImportError:
        pass
    luac = shutil.which("luac5.4") or shutil.which("luac")
    if not luac:
        return None

    def avec_luac(fichier, texte):
        r = subprocess.run([luac, "-p", str(fichier)], capture_output=True, text=True, errors="replace")
        return ["erreur de syntaxe Lua : " + r.stderr.strip()] if r.returncode != 0 else []
    return avec_luac


def verifier(base, controle, bavard=True):
    erreurs, vus = [], {}
    fichiers = sorted(RACINE.glob("*.lua"))
    if not fichiers:
        erreurs.append("aucun script à la racine du dépôt")
    if len(fichiers) > 200:
        erreurs.append("SandFly ne liste que 200 scripts par dossier")
    if base and git("rev-parse", "--verify", "--quiet", base + "^{commit}").returncode != 0:
        base = None
    for f in fichiers:
        texte = f.read_text(encoding="utf-8")
        try:
            infos = lire(texte)
            problemes = controle(f, texte) if controle else []
        except ValueError as e:
            erreurs.append("%s : %s" % (f.name, e))
            continue
        if f.name != infos["id"] + ".lua":
            problemes.append("le fichier doit s'appeler %s.lua" % infos["id"])
        if infos["id"] in vus:
            problemes.append("même identifiant que " + vus[infos["id"]])
        vus[infos["id"]] = f.name
        if base:
            ancien = git("show", "%s:%s" % (base, f.name))
            if ancien.returncode == 0 and ancien.stdout.replace("\r\n", "\n") != texte.replace("\r\n", "\n"):
                avant = lire(ancien.stdout)["version"]
                if comparer(infos["version"], avant) <= 0:
                    problemes.append("modifié sans version plus récente (%s puis %s)" % (avant, infos["version"]))
        erreurs += ["%s : %s" % (f.name, p) for p in problemes]
        if bavard and not problemes:
            print("OK %s version %s" % (f.name, infos["version"]))
    return erreurs


def main():
    a = argparse.ArgumentParser(description=__doc__)
    a.add_argument("--base", help="commit auquel comparer les versions")
    controle = controle_lua()
    erreurs = verifier(a.parse_args().base, controle)
    for e in erreurs:
        print("ERREUR " + e)
    if not controle:
        print("Attention : la syntaxe Lua n'a pas été vérifiée (module lupa absent).")
    print("Erreurs : %d" % len(erreurs))
    return 1 if erreurs else 0


if __name__ == "__main__":
    sys.exit(main())
