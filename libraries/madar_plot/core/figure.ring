/*
* Project: MadarPlot - Interactive Scientific Plotting Library for Madar
* Module: Core - Figure & HTMLLib Interactive SVG Backend
* Description: Manages subplot grids and compiles scientific figures into
* self-contained interactive HTML/SVG documents via HTMLLib (HTMLWriter).
*/

load "htmllib.ring"
load "jsonlib.ring"

class MadarFigure

    nWidth    = 1040
    nHeight   = 620
    cSupTitle = "MadarPlot Scientific Figure"
    cDir      = "ltr"
    nRows     = 1
    nCols     = 1
    aAxesList = []
    nActiveAx = 1

    func init(nW, nH) {
        if nW > 0 { nWidth = nW }
        if nH > 0 { nHeight = nH }
        # Initialize default 1x1 axes
        aAxesList = [new MadarAxes()]
        nActiveAx = 1
        return self
    }

    func suptitle(cText) {
        cSupTitle = "" + cText
        return self
    }

    func setRTL(bRTL) {
        if bRTL { cDir = "rtl" } else { cDir = "ltr" }
        return self
    }

    /*
    * Function: subplot
    * Description: Configures (nR x nC) grid and returns/activates Axes at nIdx (1-based).
    */
    func subplot(nR, nC, nIdx) {
        if nR < 1 { nR = 1 }
        if nC < 1 { nC = 1 }
        nRows = nR
        nCols = nC
        nTotal = nR * nC

        while len(aAxesList) < nTotal {
            aAxesList + (new MadarAxes())
        }

        if nIdx < 1 { nIdx = 1 }
        if nIdx > nTotal { nIdx = nTotal }
        nActiveAx = nIdx
        return aAxesList[nActiveAx]
    }

    /*
    * Function: gca
    * Description: Returns the currently active MadarAxes (Get Current Axes).
    */
    func gca() {
        if len(aAxesList) = 0 {
            aAxesList + (new MadarAxes())
            nActiveAx = 1
        }
        return aAxesList[nActiveAx]
    }

    # Direct in-place delegation to active subplot (avoids Ring value-copy on local var)
    func setTitle(cText) { aAxesList[nActiveAx].setTitle(cText); return self }
    func setXLabel(cText) { aAxesList[nActiveAx].setXLabel(cText); return self }
    func setYLabel(cText) { aAxesList[nActiveAx].setYLabel(cText); return self }
    func setGrid(bEnable) { aAxesList[nActiveAx].setGrid(bEnable); return self }
    func setLegend(bEnable) { aAxesList[nActiveAx].setLegend(bEnable); return self }
    func setXLim(nMin, nMax) { aAxesList[nActiveAx].setXLim(nMin, nMax); return self }
    func setYLim(nMin, nMax) { aAxesList[nActiveAx].setYLim(nMin, nMax); return self }
    func plot(xData, yData, aOpts) { aAxesList[nActiveAx].plot(xData, yData, aOpts); return self }
    func scatter(xData, yData, aOpts) { aAxesList[nActiveAx].scatter(xData, yData, aOpts); return self }
    func bar(aLabels, yData, aOpts) { aAxesList[nActiveAx].bar(aLabels, yData, aOpts); return self }
    func hist(xData, nBins, aOpts) { aAxesList[nActiveAx].hist(xData, nBins, aOpts); return self }
    func heatmap(xMat, aOpts) { aAxesList[nActiveAx].heatmap(xMat, aOpts); return self }
    func surface3d(xMat, aOpts) { aAxesList[nActiveAx].surface3d(xMat, aOpts); return self }
    func scatter3d(xData, yData, zData, aOpts) { aAxesList[nActiveAx].scatter3d(xData, yData, zData, aOpts); return self }

    /*
    * Function: renderHTML
    * Description: Builds a self-contained interactive HTML/SVG document via HTMLLib.
    */
    func renderHTML() {
        oHTML = new HTMLWriter
        oHTML.setTitle(cSupTitle)
        oHTML.setDirection(cDir)

        # Build JSON specification for all subplots
        nCount = nRows * nCols
        aSpecs = []
        bHas3D = false
        for nI = 1 to nCount {
            sp = aAxesList[nI].buildSpec()
            if sp[:is_3d] { bHas3D = true }
            aSpecs + sp
        }
        if bHas3D {
            oHTML.enableThreeJS()
            oHTML.enableOrbitControls()
        }
        cSpecJSON = list2json([
            :suptitle = cSupTitle,
            :rows     = nRows,
            :cols     = nCols,
            :axes     = aSpecs
        ])

        oHTML.addRawCSS(getPlotCSS())

        cContainer = f'<div class="mp-wrapper"><div class="mp-header"><h2>{cSupTitle}</h2><span class="mp-badge">MadarPlot Interactive SVG</span></div><div id="mp-grid" class="mp-grid" style="grid-template-columns: repeat({nCols}, 1fr);"></div></div>'
        oHTML.addRawHTML(cContainer)

        cJS = "const MADAR_PLOT_SPEC = " + cSpecJSON + ";" + nl + getPlotJS()
        oHTML.addInlineScript(cJS)

        return oHTML.render()
    }

    /*
    * Function: savefig
    * Description: Exports the interactive figure to an HTML file.
    */
    func savefig(cFilePath) {
        cHTML = renderHTML()
        write(cFilePath, cHTML)
        return true
    }

    /*
    * Function: show
    * Description: Saves figure to target path (or temp HTML) and launches in browser.
    */
    func show(cFilePath) {
        if len(cFilePath) = 0 {
            cFilePath = "madar_plot_view.html"
        }
        savefig(cFilePath)
        if isWindows() {
            system('start "" "' + cFilePath + '"')
        }
        return true
    }

    func serve(nPort) {
        madarplot_serve_html(renderHTML(), nPort)
    }

    private

    func getPlotCSS() {
        return `
body { margin: 0; background: #f8fafc; color: #0f172a; font-family: 'Segoe UI', system-ui, sans-serif; }
.mp-wrapper { max-width: 1360px; margin: 18px auto; padding: 0 18px; }
.mp-header { display: flex; justify-content: space-between; align-items: center; margin-bottom: 14px; border-bottom: 2px solid #e2e8f0; padding-bottom: 10px; }
.mp-header h2 { margin: 0; font-size: 20px; color: #0f172a; }
.mp-badge { background: #ecfdf5; color: #047857; border: 1px solid #a7f3d0; padding: 3px 10px; border-radius: 999px; font-size: 12px; font-weight: 600; }
.mp-grid { display: grid; gap: 18px; }
.mp-card { background: #ffffff; border: 1px solid #cbd5e1; border-radius: 10px; padding: 12px; box-shadow: 0 1px 3px rgba(0,0,0,0.06); }
.mp-toolbar { display: flex; justify-content: space-between; align-items: center; margin-bottom: 8px; gap: 8px; flex-wrap: wrap; }
.mp-coords { font-family: Consolas, monospace; font-size: 12px; color: #475569; background: #f1f5f9; padding: 3px 8px; border-radius: 4px; }
.mp-btns button { background: #f1f5f9; border: 1px solid #cbd5e1; color: #1e293b; padding: 4px 10px; border-radius: 5px; font-size: 12px; cursor: pointer; font-weight: 600; }
.mp-btns button:hover { background: #e2e8f0; }
.mp-svg { width: 100%; height: auto; display: block; cursor: crosshair; user-select: none; }
.mp-legend { display: flex; flex-wrap: wrap; gap: 10px; margin-top: 8px; justify-content: center; }
.mp-leg-item { display: flex; align-items: center; gap: 5px; font-size: 12px; cursor: pointer; padding: 2px 7px; border-radius: 4px; border: 1px solid #e2e8f0; background: #f8fafc; }
.mp-leg-item.hidden { opacity: 0.4; text-decoration: line-through; }
.mp-swatch { width: 12px; height: 12px; border-radius: 3px; display: inline-block; }
`
    }

    func getPlotJS() {
        return `
window.addEventListener('load', function() {
  const grid = document.getElementById('mp-grid');
  const W = 620, H = 380, PAD = { l: 64, r: 24, t: 38, b: 50 };
  const PW = W - PAD.l - PAD.r, PH = H - PAD.t - PAD.b;

  function fmt(v) {
    if (Math.abs(v) >= 1000 || (Math.abs(v) > 0 && Math.abs(v) < 0.01)) return v.toExponential(1);
    return Number(v.toFixed(2)).toString();
  }

  function cmapColor(t, cmap) {
    t = Math.max(0, Math.min(1, t));
    const stops = cmap === 'plasma'
      ? [[13,8,135],[126,3,168],[204,71,120],[248,149,64],[240,249,33]]
      : [[68,1,84],[59,82,139],[33,145,140],[94,201,98],[253,231,37]];
    const idx = t * (stops.length - 1), i = Math.floor(idx), f = idx - i;
    const c1 = stops[i], c2 = stops[Math.min(i + 1, stops.length - 1)];
    const r = Math.round(c1[0] + (c2[0] - c1[0]) * f);
    const g = Math.round(c1[1] + (c2[1] - c1[1]) * f);
    const b = Math.round(c1[2] + (c2[2] - c1[2]) * f);
    return { css: 'rgb('+r+','+g+','+b+')', r: r/255, g: g/255, b: b/255 };
  }

  function render3D(card, ax, coordsEl, btns) {
    coordsEl.textContent = '3D WebGL (Drag: Orbit | Scroll: Zoom)';
    const wrap = document.createElement('div');
    wrap.style.cssText = 'width:100%;height:380px;border-radius:6px;overflow:hidden;background:#0f172a;position:relative;';
    if (ax.title) {
      const ttl = document.createElement('div');
      ttl.textContent = ax.title;
      ttl.style.cssText = 'position:absolute;top:8px;left:12px;color:#f1f5f9;font-size:13px;font-weight:700;z-index:2;pointer-events:none;';
      wrap.appendChild(ttl);
    }
    card.appendChild(wrap);

    const w = wrap.clientWidth || 600, h = 380;
    const scene = new THREE.Scene();
    scene.background = new THREE.Color(0x0f172a);
    const camera = new THREE.PerspectiveCamera(45, w / h, 0.1, 1000);
    camera.position.set(10, 8, 12);
    const renderer = new THREE.WebGLRenderer({ antialias: true });
    renderer.setSize(w, h);
    wrap.appendChild(renderer.domElement);

    const controls = new THREE.OrbitControls(camera, renderer.domElement);
    controls.enableDamping = true;
    scene.add(new THREE.AmbientLight(0xffffff, 0.75));
    const dl = new THREE.DirectionalLight(0xffffff, 0.65); dl.position.set(8, 14, 10); scene.add(dl);
    scene.add(new THREE.GridHelper(12, 12, 0x334155, 0x1e293b));
    scene.add(new THREE.AxesHelper(6));

    ax.series.forEach(s => {
      if (s.type === 'surface3d' && s.rows > 1 && s.cols > 1) {
        const geo = new THREE.PlaneGeometry(10, 10, s.cols - 1, s.rows - 1);
        geo.rotateX(-Math.PI / 2);
        const pos = geo.attributes.position;
        const colors = [];
        const zRange = (s.zmax - s.zmin) || 1;
        for (let r = 0; r < s.rows; r++) {
          for (let c = 0; c < s.cols; c++) {
            const idx = r * s.cols + c;
            const zVal = s.matrix[r][c];
            const t = (zVal - s.zmin) / zRange;
            pos.setY(idx, t * 4.5);
            const col = cmapColor(t, s.cmap || 'viridis');
            colors.push(col.r, col.g, col.b);
          }
        }
        geo.setAttribute('color', new THREE.Float32BufferAttribute(colors, 3));
        geo.computeVertexNormals();
        const mat = new THREE.MeshStandardMaterial({ vertexColors: true, side: THREE.DoubleSide, roughness: 0.45, metalness: 0.1 });
        scene.add(new THREE.Mesh(geo, mat));
        if (s.wireframe) {
          const wf = new THREE.WireframeGeometry(geo);
          scene.add(new THREE.LineSegments(wf, new THREE.LineBasicMaterial({ color: 0x0f172a, opacity: 0.28, transparent: true })));
        }
      } else if (s.type === 'scatter3d') {
        const spGeo = new THREE.SphereGeometry(s.size || 0.18, 12, 12);
        const spMat = new THREE.MeshStandardMaterial({ color: s.color || '#38bdf8' });
        for (let i = 0; i < s.x.length; i++) {
          const m = new THREE.Mesh(spGeo, spMat);
          m.position.set(s.x[i], s.z[i], s.y[i]);
          scene.add(m);
        }
      }
    });

    btns.innerHTML = '';
    const bReset = document.createElement('button'); bReset.textContent = 'Reset 3D View';
    bReset.onclick = () => { camera.position.set(10, 8, 12); controls.target.set(0, 0, 0); controls.update(); };
    btns.appendChild(bReset);

    function animate() {
      requestAnimationFrame(animate);
      controls.update();
      renderer.render(scene, camera);
    }
    animate();
  }

  function render3DFallback(card, ax, coordsEl, btns) {
    coordsEl.textContent = '3D Canvas (Drag to Rotate)';
    const canvas = document.createElement('canvas');
    canvas.width = 620; canvas.height = 380;
    canvas.style.cssText = 'width:100%;height:auto;border-radius:6px;background:#0f172a;cursor:grab;display:block;';
    card.appendChild(canvas);
    const ctx = canvas.getContext('2d');
    let yaw = 0.65, pitch = 0.55, drag = false, lx = 0, ly = 0;

    function proj(x, y, z) {
      const cy = Math.cos(yaw), sy = Math.sin(yaw);
      const cp = Math.cos(pitch), sp = Math.sin(pitch);
      const x1 = x * cy - y * sy, y1 = x * sy + y * cy;
      const y2 = y1 * cp - z * sp, z2 = y1 * sp + z * cp;
      const scale = 260 / (8 + y2 * 0.25);
      return { sx: canvas.width/2 + x1 * scale, sy: canvas.height/2 + 30 - z2 * scale, d: y2 };
    }

    function draw3D() {
      ctx.fillStyle = '#0f172a'; ctx.fillRect(0, 0, canvas.width, canvas.height);
      if (ax.title) { ctx.fillStyle = '#f1f5f9'; ctx.font = 'bold 13px Segoe UI'; ctx.fillText(ax.title, 14, 22); }
      ax.series.forEach(s => {
        if (s.type === 'surface3d' && s.rows > 1 && s.cols > 1) {
          const zRange = (s.zmax - s.zmin) || 1;
          const quads = [];
          for (let r = 0; r < s.rows - 1; r++) {
            for (let c = 0; c < s.cols - 1; c++) {
              const pts = [[r,c],[r+1,c],[r+1,c+1],[r,c+1]].map(([rr,cc]) => {
                const nx = ((cc / (s.cols - 1)) - 0.5) * 8;
                const ny = ((rr / (s.rows - 1)) - 0.5) * 8;
                const nz = (((s.matrix[rr][cc] - s.zmin) / zRange) - 0.3) * 4;
                return proj(nx, ny, nz);
              });
              const avgD = (pts[0].d + pts[1].d + pts[2].d + pts[3].d) / 4;
              const t = (s.matrix[r][c] - s.zmin) / zRange;
              quads.push({ pts, avgD, col: cmapColor(t, s.cmap || 'viridis').css });
            }
          }
          quads.sort((a, b) => b.avgD - a.avgD);
          quads.forEach(q => {
            ctx.beginPath();
            ctx.moveTo(q.pts[0].sx, q.pts[0].sy);
            for (let k = 1; k < 4; k++) ctx.lineTo(q.pts[k].sx, q.pts[k].sy);
            ctx.closePath();
            ctx.fillStyle = q.col; ctx.fill();
            if (s.wireframe) { ctx.strokeStyle = 'rgba(15,23,42,0.45)'; ctx.lineWidth = 0.8; ctx.stroke(); }
          });
        } else if (s.type === 'scatter3d') {
          for (let i = 0; i < s.x.length; i++) {
            const p = proj(s.x[i], s.y[i], s.z[i]);
            ctx.beginPath(); ctx.arc(p.sx, p.sy, 4, 0, Math.PI * 2);
            ctx.fillStyle = s.color || '#38bdf8'; ctx.fill();
          }
        }
      });
    }
    canvas.onmousedown = e => { drag = true; lx = e.clientX; ly = e.clientY; };
    window.addEventListener('mouseup', () => { drag = false; });
    canvas.onmousemove = e => {
      if (!drag) return;
      yaw += (e.clientX - lx) * 0.01; pitch = Math.max(-1.4, Math.min(1.4, pitch + (e.clientY - ly) * 0.01));
      lx = e.clientX; ly = e.clientY; draw3D();
    };
    btns.innerHTML = '';
    const bReset = document.createElement('button'); bReset.textContent = 'Reset 3D View';
    bReset.onclick = () => { yaw = 0.65; pitch = 0.55; draw3D(); };
    btns.appendChild(bReset);
    draw3D();
  }

  MADAR_PLOT_SPEC.axes.forEach((ax, axIdx) => {
    const card = document.createElement('div');
    card.className = 'mp-card';

    const toolbar = document.createElement('div');
    toolbar.className = 'mp-toolbar';
    const coordsEl = document.createElement('span');
    coordsEl.className = 'mp-coords';
    coordsEl.textContent = 'x: -, y: -';

    const btns = document.createElement('div');
    btns.className = 'mp-btns';
    const bReset = document.createElement('button'); bReset.textContent = 'Reset Zoom';
    const bSvg   = document.createElement('button'); bSvg.textContent = 'Export SVG';
    const bPng   = document.createElement('button'); bPng.textContent = 'Export PNG';
    btns.append(bReset, ' ', bSvg, ' ', bPng);
    toolbar.append(coordsEl, btns);

    if (ax.is_3d) {
      card.append(toolbar);
      grid.appendChild(card);
      if (typeof THREE !== 'undefined') {
        render3D(card, ax, coordsEl, btns);
      } else {
        render3DFallback(card, ax, coordsEl, btns);
      }
      return;
    }

    const svgNS = 'http://www.w3.org/2000/svg';
    const svg = document.createElementNS(svgNS, 'svg');
    svg.setAttribute('viewBox', '0 0 ' + W + ' ' + H);
    svg.setAttribute('class', 'mp-svg');

    const legend = document.createElement('div');
    legend.className = 'mp-legend';

    card.append(toolbar, svg, legend);
    grid.appendChild(card);

    let view = {
      xmin: ax.xticks.min, xmax: ax.xticks.max,
      ymin: ax.yticks.min, ymax: ax.yticks.max
    };
    const origView = { ...view };
    const hiddenSeries = new Set();

    function sx(x) { return PAD.l + ((x - view.xmin) / (view.xmax - view.xmin || 1)) * PW; }
    function sy(y) { return PAD.t + PH - ((y - view.ymin) / (view.ymax - view.ymin || 1)) * PH; }
    function ix(px) { return view.xmin + ((px - PAD.l) / PW) * (view.xmax - view.xmin); }
    function iy(py) { return view.ymin + ((PAD.t + PH - py) / PH) * (view.ymax - view.ymin); }

    function draw() {
      let out = '<defs><clipPath id="clip-' + axIdx + '"><rect x="' + PAD.l + '" y="' + PAD.t + '" width="' + PW + '" height="' + PH + '"/></clipPath></defs>';
      out += '<rect x="0" y="0" width="' + W + '" height="' + H + '" fill="#ffffff"/>';

      // Title & Axis Labels
      if (ax.title) out += '<text x="' + (PAD.l + PW/2) + '" y="22" text-anchor="middle" font-size="14" font-weight="700" fill="#0f172a">' + ax.title + '</text>';
      if (ax.xlabel) out += '<text x="' + (PAD.l + PW/2) + '" y="' + (H - 8) + '" text-anchor="middle" font-size="12" fill="#334155">' + ax.xlabel + '</text>';
      if (ax.ylabel) out += '<text x="16" y="' + (PAD.t + PH/2) + '" text-anchor="middle" font-size="12" fill="#334155" transform="rotate(-90 16 ' + (PAD.t + PH/2) + ')">' + ax.ylabel + '</text>';

      // Grid & Ticks
      const xStep = ax.xticks.step || 1;
      const yStep = ax.yticks.step || 1;
      if (!ax.categorical) {
        const nxStart = Math.ceil(view.xmin / xStep) * xStep;
        for (let t = nxStart; t <= view.xmax + xStep*0.01; t += xStep) {
          const px = sx(t);
          if (px >= PAD.l - 1 && px <= PAD.l + PW + 1) {
            if (ax.grid) out += '<line x1="' + px + '" y1="' + PAD.t + '" x2="' + px + '" y2="' + (PAD.t + PH) + '" stroke="#e2e8f0" stroke-width="1"/>';
            out += '<line x1="' + px + '" y1="' + (PAD.t + PH) + '" x2="' + px + '" y2="' + (PAD.t + PH + 5) + '" stroke="#475569"/>';
            out += '<text x="' + px + '" y="' + (PAD.t + PH + 18) + '" text-anchor="middle" font-size="11" fill="#475569">' + fmt(t) + '</text>';
          }
        }
      } else if (ax.categories) {
        ax.categories.forEach((lbl, i) => {
          const px = sx(i + 1);
          if (px >= PAD.l && px <= PAD.l + PW) {
            out += '<text x="' + px + '" y="' + (PAD.t + PH + 18) + '" text-anchor="middle" font-size="11" fill="#475569">' + lbl + '</text>';
          }
        });
      }

      const nyStart = Math.ceil(view.ymin / yStep) * yStep;
      for (let t = nyStart; t <= view.ymax + yStep*0.01; t += yStep) {
        const py = sy(t);
        if (py >= PAD.t - 1 && py <= PAD.t + PH + 1) {
          if (ax.grid) out += '<line x1="' + PAD.l + '" y1="' + py + '" x2="' + (PAD.l + PW) + '" y2="' + py + '" stroke="#e2e8f0" stroke-width="1"/>';
          out += '<line x1="' + (PAD.l - 5) + '" y1="' + py + '" x2="' + PAD.l + '" y2="' + py + '" stroke="#475569"/>';
          out += '<text x="' + (PAD.l - 8) + '" y="' + (py + 4) + '" text-anchor="end" font-size="11" fill="#475569">' + fmt(t) + '</text>';
        }
      }

      // Series Layer (clipped)
      out += '<g clip-path="url(#clip-' + axIdx + ')">';
      ax.series.forEach((s, sIdx) => {
        if (hiddenSeries.has(sIdx)) return;
        if (s.type === 'line') {
          let d = '';
          for (let i = 0; i < s.x.length; i++) {
            d += (i === 0 ? 'M' : 'L') + sx(s.x[i]).toFixed(2) + ',' + sy(s.y[i]).toFixed(2) + ' ';
          }
          const dash = s.style === 'dashed' ? ' stroke-dasharray="6,4"' : '';
          out += '<path d="' + d + '" fill="none" stroke="' + s.color + '" stroke-width="' + (s.linewidth || 2) + '"' + dash + '/>';
        } else if (s.type === 'scatter') {
          for (let i = 0; i < s.x.length; i++) {
            out += '<circle cx="' + sx(s.x[i]).toFixed(2) + '" cy="' + sy(s.y[i]).toFixed(2) + '" r="' + (s.size || 4.5) + '" fill="' + s.color + '" fill-opacity="' + (s.alpha || 0.85) + '"/>';
          }
        } else if (s.type === 'bar') {
          const bw = (PW / (view.xmax - view.xmin || 1)) * 0.55;
          const y0 = sy(0);
          for (let i = 0; i < s.x.length; i++) {
            const cx = sx(s.x[i]) - bw/2;
            const cy = sy(s.y[i]);
            const bh = Math.max(0, y0 - cy);
            out += '<rect x="' + cx.toFixed(2) + '" y="' + cy.toFixed(2) + '" width="' + bw.toFixed(2) + '" height="' + bh.toFixed(2) + '" fill="' + s.color + '" fill-opacity="0.88" rx="2"/>';
          }
        } else if (s.type === 'hist') {
          const y0 = sy(0);
          for (let i = 0; i < s.x.length; i++) {
            const xL = sx(s.edges[i]), xR = sx(s.edges[i+1]);
            const cy = sy(s.y[i]);
            const bh = Math.max(0, y0 - cy);
            out += '<rect x="' + xL.toFixed(2) + '" y="' + cy.toFixed(2) + '" width="' + Math.max(1, xR - xL - 1).toFixed(2) + '" height="' + bh.toFixed(2) + '" fill="' + s.color + '" fill-opacity="0.82" stroke="#ffffff" stroke-width="1"/>';
          }
        } else if (s.type === 'heatmap' && s.rows > 0 && s.cols > 0) {
          const zRange = (s.zmax - s.zmin) || 1;
          for (let r = 0; r < s.rows; r++) {
            for (let c = 0; c < s.cols; c++) {
              const val = s.matrix[r][c];
              const t = (val - s.zmin) / zRange;
              const col = cmapColor(t, s.cmap || 'viridis');
              const x0 = sx(c + 0.5), x1 = sx(c + 1.5);
              const y0 = sy(r + 1.5), y1 = sy(r + 0.5);
              const cw = Math.max(1, x1 - x0), ch = Math.max(1, y1 - y0);
              out += '<rect x="' + x0.toFixed(2) + '" y="' + y0.toFixed(2) + '" width="' + cw.toFixed(2) + '" height="' + ch.toFixed(2) + '" fill="' + col.css + '" stroke="#ffffff" stroke-width="0.6"/>';
              if (s.rows <= 8 && s.cols <= 8 && cw > 28 && ch > 18) {
                const txtCol = t > 0.55 ? '#0f172a' : '#ffffff';
                out += '<text x="' + (x0 + cw/2).toFixed(1) + '" y="' + (y0 + ch/2 + 4).toFixed(1) + '" text-anchor="middle" font-size="10" font-weight="600" fill="' + txtCol + '">' + fmt(val) + '</text>';
              }
            }
          }
        }
      });
      out += '</g>';

      // Plot Box Border & Crosshair Group
      out += '<rect x="' + PAD.l + '" y="' + PAD.t + '" width="' + PW + '" height="' + PH + '" fill="none" stroke="#334155" stroke-width="1.2"/>';
      out += '<g id="ch-' + axIdx + '" style="display:none"><line id="chx-' + axIdx + '" stroke="#94a3b8" stroke-dasharray="3,3"/><line id="chy-' + axIdx + '" stroke="#94a3b8" stroke-dasharray="3,3"/></g>';
      svg.innerHTML = out;
    }

    if (ax.legend && ax.series.length > 0) {
      ax.series.forEach((s, sIdx) => {
        const item = document.createElement('div');
        item.className = 'mp-leg-item';
        item.innerHTML = '<span class="mp-swatch" style="background:' + s.color + '"></span><span>' + (s.label || 'Series') + '</span>';
        item.onclick = () => {
          if (hiddenSeries.has(sIdx)) { hiddenSeries.delete(sIdx); item.classList.remove('hidden'); }
          else { hiddenSeries.add(sIdx); item.classList.add('hidden'); }
          draw();
        };
        legend.appendChild(item);
      });
    }

    // Mouse Wheel Zoom
    svg.addEventListener('wheel', (e) => {
      e.preventDefault();
      const rect = svg.getBoundingClientRect();
      const px = ((e.clientX - rect.left) / rect.width) * W;
      const py = ((e.clientY - rect.top) / rect.height) * H;
      const mx = ix(px), my = iy(py);
      const factor = e.deltaY < 0 ? 0.85 : 1.18;
      view.xmin = mx - (mx - view.xmin) * factor;
      view.xmax = mx + (view.xmax - mx) * factor;
      view.ymin = my - (my - view.ymin) * factor;
      view.ymax = my + (view.ymax - my) * factor;
      draw();
    });

    // Drag Pan & Crosshair
    let dragging = false, lastX = 0, lastY = 0;
    svg.addEventListener('mousedown', (e) => { dragging = true; lastX = e.clientX; lastY = e.clientY; });
    window.addEventListener('mouseup', () => { dragging = false; });
    svg.addEventListener('mousemove', (e) => {
      const rect = svg.getBoundingClientRect();
      const px = ((e.clientX - rect.left) / rect.width) * W;
      const py = ((e.clientY - rect.top) / rect.height) * H;
      if (dragging) {
        const dx = ((e.clientX - lastX) / rect.width) * W / PW * (view.xmax - view.xmin);
        const dy = ((e.clientY - lastY) / rect.height) * H / PH * (view.ymax - view.ymin);
        view.xmin -= dx; view.xmax -= dx;
        view.ymin += dy; view.ymax += dy;
        lastX = e.clientX; lastY = e.clientY;
        draw();
      }
      if (px >= PAD.l && px <= PAD.l + PW && py >= PAD.t && py <= PAD.t + PH) {
        coordsEl.textContent = 'x: ' + fmt(ix(px)) + ', y: ' + fmt(iy(py));
        const ch = document.getElementById('ch-' + axIdx);
        const chx = document.getElementById('chx-' + axIdx);
        const chy = document.getElementById('chy-' + axIdx);
        if (ch && chx && chy) {
          ch.style.display = 'block';
          chx.setAttribute('x1', px); chx.setAttribute('x2', px); chx.setAttribute('y1', PAD.t); chx.setAttribute('y2', PAD.t + PH);
          chy.setAttribute('x1', PAD.l); chy.setAttribute('x2', PAD.l + PW); chy.setAttribute('y1', py); chy.setAttribute('y2', py);
        }
      }
    });
    svg.addEventListener('mouseleave', () => {
      const ch = document.getElementById('ch-' + axIdx);
      if (ch) ch.style.display = 'none';
    });

    function buildStandaloneSVG() {
      const clone = svg.cloneNode(true);
      clone.setAttribute('xmlns', 'http://www.w3.org/2000/svg');
      clone.setAttribute('xmlns:xlink', 'http://www.w3.org/1999/xlink');
      clone.setAttribute('width', W);
      clone.setAttribute('height', H);
      return '<?xml version="1.0" encoding="UTF-8"?>\n' + new XMLSerializer().serializeToString(clone);
    }

    bReset.onclick = () => { view = { ...origView }; draw(); };
    bSvg.onclick = () => {
      const svgStr = buildStandaloneSVG();
      const blob = new Blob([svgStr], { type: 'image/svg+xml;charset=utf-8' });
      const url = URL.createObjectURL(blob);
      const a = document.createElement('a');
      a.href = url;
      a.download = 'madar_plot_' + (axIdx + 1) + '.svg';
      document.body.appendChild(a);
      a.click();
      document.body.removeChild(a);
      setTimeout(() => URL.revokeObjectURL(url), 1000);
    };
    bPng.onclick = () => {
      const svgStr = buildStandaloneSVG();
      const img = new Image();
      const svgBlob = new Blob([svgStr], { type: 'image/svg+xml;charset=utf-8' });
      const url = URL.createObjectURL(svgBlob);
      img.onload = () => {
        const c = document.createElement('canvas');
        c.width = W * 2; c.height = H * 2;
        const ctx = c.getContext('2d');
        ctx.fillStyle = '#ffffff';
        ctx.fillRect(0, 0, c.width, c.height);
        ctx.drawImage(img, 0, 0, c.width, c.height);
        const a = document.createElement('a');
        a.href = c.toDataURL('image/png');
        a.download = 'madar_plot_' + (axIdx + 1) + '.png';
        document.body.appendChild(a);
        a.click();
        document.body.removeChild(a);
        URL.revokeObjectURL(url);
      };
      img.src = url;
    };

    draw();
  });
});
`
    }
