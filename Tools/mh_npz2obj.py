"""MakeHuman 编译网格 .npz → .obj（MPFB 只认 obj）。python3 Tools/mh_npz2obj.py <data 目录>"""
import sys, glob, numpy as np
for f in glob.glob(sys.argv[1] + "/**/*.npz", recursive=True):
    if not any(k in f for k in ("/clothes/", "/hair/", "/eyes/", "/eyebrows/", "/eyelashes/", "/teeth/")): continue
    z = np.load(f, allow_pickle=False)
    if "coord" not in z.files: continue
    uv = "fuvs" in z.files and len(z["texco"]) > 0
    with open(f[:-4] + ".obj", "w") as o:
        for v in z["coord"]: o.write("v %.5f %.5f %.5f\n" % tuple(v))
        if uv:
            for t in z["texco"]: o.write("vt %.5f %.5f\n" % tuple(t))
        for i, p in enumerate(z["fvert"]):
            k = len(p) if p[-1] != p[0] else len(p) - 1
            o.write("f " + " ".join((f"{p[j]+1}/{z['fuvs'][i][j]+1}" if uv else str(p[j] + 1)) for j in range(k)) + "\n")
