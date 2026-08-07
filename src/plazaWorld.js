import * as THREE from 'three';
import * as CANNON from 'cannon-es';
import { buildCat } from './catBuilder.js';
import { RoundedBoxGeometry } from 'three/addons/geometries/RoundedBoxGeometry.js';

const ROOM = 9;
const ORIGIN = new THREE.Vector3(100, 0, 100);
const palette = ['#f3c47f', '#db8b72', '#8db9b2', '#9b8bc0', '#d8a7b1', '#7890aa'];
const PUBLIC_APPEARANCE_KEYS = new Set([
  'coatId', 'pose', 'eyeColor', 'oddEyes', 'eyeColorRight',
  'headSize', 'chubbiness', 'legLength', 'earSize', 'eyeSize', 'eyeSpacing',
  'irisScale', 'irisHighlightScale', 'wateryEyes', 'wateryEyeShape',
  'tailLength', 'tailCurl', 'fluffy', 'furFluff', 'outlineJitter',
]);
const PUBLIC_POSES = new Set(['standing', 'loaf', 'containerCrouch', 'stretch', 'biped', 'slouchSit', 'humanSit', 'sideFlat', 'banana']);

function material(color, roughness = 0.84) { return new THREE.MeshStandardMaterial({ color, roughness }); }
function box(w, h, d, color) { const m = new THREE.Mesh(new THREE.BoxGeometry(w, h, d), material(color)); m.position.y = h / 2; return m; }
function roundedBox(w, h, d, radius, color, options = {}) {
  return new THREE.Mesh(
    new RoundedBoxGeometry(w, h, d, 4, radius),
    new THREE.MeshToonMaterial({ color })
  );
}
function hash(text = '') { let value = 2166136261; for (const ch of text) value = Math.imul(value ^ ch.charCodeAt(0), 16777619); return value >>> 0; }

function decodedAppearance(appearance = {}) {
  return Object.fromEntries(Object.entries(appearance).filter(([key]) => PUBLIC_APPEARANCE_KEYS.has(key)).map(([key, raw]) => {
    if (raw === 'true' || raw === 'false') return [key, raw === 'true'];
    const numeric = Number(raw);
    return [key, raw !== '' && Number.isFinite(numeric) ? numeric : raw];
  }));
}

function customizedCat(record, baseParams) {
  const appearance = decodedAppearance(record.appearance);
  const requestedPose = appearance.pose ?? (record.isSelf ? baseParams.pose : 'standing');
  const cat = buildCat({
    ...baseParams,
    ...appearance,
    seed: hash(record.id),
    pose: PUBLIC_POSES.has(requestedPose) ? requestedPose : 'standing',
    motionDebug: false,
    motionStateMachine: false,
  }, 'draft');
  cat.userData.plazaFullCat = true;
  cat.userData.plazaCatID = record.id;
  cat.traverse((item) => {
    if (!item.isMesh) return;
    item.userData.plazaCatID = record.id;
    item.castShadow = true;
    item.receiveShadow = true;
  });
  return cat;
}

function simpleCat(record, index) {
  const group = new THREE.Group();
  group.userData.plazaCatID = record.id;
  const base = record.appearance?.dynamicCoatBase || palette[hash(record.id) % palette.length];
  const coat = material(base);
  const body = new THREE.Mesh(new THREE.SphereGeometry(.48, index < 4 ? 16 : 9, index < 4 ? 12 : 7), coat);
  body.scale.set(.9, 1.08, 1.25); body.position.y = .64; group.add(body);
  const head = new THREE.Mesh(new THREE.SphereGeometry(.39, index < 4 ? 16 : 9, index < 4 ? 12 : 7), coat);
  head.position.set(0, 1.18, .25); group.add(head);
  const earGeo = new THREE.ConeGeometry(.16, .34, 4);
  for (const side of [-1, 1]) { const ear = new THREE.Mesh(earGeo, coat); ear.position.set(side * .23, 1.5, .22); ear.rotation.z = side * -.18; group.add(ear); }
  const eyeMat = material(record.appearance?.eyeColor || '#5c4730');
  for (const side of [-1, 1]) { const eye = new THREE.Mesh(new THREE.SphereGeometry(.055, 8, 6), eyeMat); eye.position.set(side * .14, 1.23, .59); group.add(eye); }
  const tail = new THREE.Mesh(new THREE.CylinderGeometry(.065, .09, .85, 8), coat);
  tail.position.set(.48, .72, -.2); tail.rotation.z = -.8; group.add(tail);
  group.traverse((item) => { if (item.isMesh) { item.castShadow = index < 4; item.receiveShadow = true; item.userData.plazaCatID = record.id; } });
  return group;
}

export function createPlazaWorld({ scene, camera, controls, canvas, postMessage, hiddenObjects = [], getBaseParams = () => ({}), getToyModels = () => [] }) {
  const world = new THREE.Group(); world.name = 'infinite-cat-house'; world.visible = false; scene.add(world);
  const plazaToys = new THREE.Group(); plazaToys.name = 'plaza-shared-toys'; world.add(plazaToys);
  const physics = new CANNON.World({ gravity: new CANNON.Vec3(0, -8.6, 0) });
  physics.allowSleep = true;
  const floorBody = new CANNON.Body({ mass: 0, shape: new CANNON.Plane() });
  floorBody.quaternion.setFromEuler(-Math.PI / 2, 0, 0); floorBody.position.y = .1; physics.addBody(floorBody);
  const plazaToyEntries = [];
  const chunks = new Map(); const cats = new Map(); const catShadows = new Map(); const labels = new Map();
  const raycaster = new THREE.Raycaster(); const pointer = new THREE.Vector2();
  let active = false; let records = []; let savedCamera = null; let lastChunk = '';
  let deviceWobble = 0; let deviceImpact = 0;
  let lastDeviceImpact = 0; let deviceKickCooldown = 0;
  let draggedToy = null; let lastPhysicsTime = 0;
  const dragPlane = new THREE.Plane(new THREE.Vector3(0, 1, 0), -.42);
  const dragPoint = new THREE.Vector3();

  function rebuildSharedToys() {
    plazaToyEntries.forEach((entry) => {
      physics.removeBody(entry.body);
      entry.shadow?.geometry?.dispose?.();
      entry.shadow?.material?.dispose?.();
    });
    plazaToyEntries.length = 0;
    plazaToys.clear();
    const placements = [
      [-1.05, 0, 1.05], [.95, 0, 1.28], [-1.65, 0, -.25],
      [1.52, 0, -.42], [-.35, 0, -1.55], [2.15, 0, 1.55],
      [-2.2, 0, 1.48], [1.92, 0, -1.72],
    ];
    const sourceToys = getToyModels();
    const take = (kind, count) => sourceToys.filter((toy) => toy.kind === kind).slice(0, count);
    // Keep the plaza varied and deterministic. Slicing the raw array used to
    // select the bed plus five yarn balls, leaving every fish behind.
    const selectedToys = [
      ...take('bed', 1), ...take('ball', 1), ...take('yarn', 2),
      ...take('fish', 2), ...take('duck', 2),
    ];
    selectedToys.forEach((toy, index) => {
      const clone = toy.mesh.clone(true);
      clone.position.set(ORIGIN.x + placements[index][0], 0, ORIGIN.z + placements[index][2]);
      clone.rotation.set(0, hash(`${toy.kind}:${index}`) % 628 / 100, 0);
      clone.userData.plazaToy = true;
      clone.userData.plazaToyKind = toy.kind;
      clone.userData.plazaBaseY = clone.position.y;
      clone.traverse((item) => {
        if (!item.isMesh) return;
        item.castShadow = true;
        item.receiveShadow = true;
      });
      const radius = Math.max(.13, Math.min(toy.radius || .24, .42));
      let shape = new CANNON.Sphere(radius);
      let restingY = .1 + radius;
      let visualYOffset = 0;
      if (toy.kind === 'bed') {
        shape = new CANNON.Box(new CANNON.Vec3(.4, .115, .4));
        restingY = .1 + .115;
        // The bowl mesh is authored from its bottom, unlike centered balls.
        visualYOffset = -.11;
      } else if (toy.kind === 'fish') {
        shape = new CANNON.Box(new CANNON.Vec3(.34, .125, .13));
        restingY = .1 + .125;
      } else if (toy.kind === 'duck') {
        shape = new CANNON.Box(new CANNON.Vec3(.22, .16, .17));
        restingY = .1 + .16;
        visualYOffset = -.055;
      }
      const body = new CANNON.Body({
        mass: toy.kind === 'ball' || toy.kind === 'yarn' ? .28 : .38,
        shape,
        position: new CANNON.Vec3(clone.position.x, restingY, clone.position.z),
        linearDamping: .18,
        angularDamping: .24,
        allowSleep: true,
      });
      body.quaternion.setFromEuler(clone.rotation.x, clone.rotation.y, clone.rotation.z);
      physics.addBody(body);
      const shadowProfile = toy.kind === 'fish' ? [1.18, .48] : toy.kind === 'duck' ? [.86, .66] : [1, .78];
      const shadow = new THREE.Mesh(
        new THREE.CircleGeometry(radius, 24),
        new THREE.MeshBasicMaterial({ color: '#6e5548', transparent: true, opacity: .2, depthWrite: false, side: THREE.DoubleSide })
      );
      shadow.rotation.x = -Math.PI / 2;
      shadow.scale.set(shadowProfile[0], shadowProfile[1], 1);
      shadow.position.set(clone.position.x, .112, clone.position.z);
      shadow.renderOrder = 3;
      shadow.raycast = () => {};
      shadow.userData.plazaToyShadow = true;
      plazaToys.add(shadow);
      clone.userData.plazaBody = body;
      plazaToyEntries.push({ clone, body, radius, shadow, shadowProfile, kind: toy.kind, visualYOffset });
      plazaToys.add(clone);
    });
  }

  const entryDoor = new THREE.Group(); entryDoor.name = 'plaza-entry-door'; entryDoor.position.set(1.72, 0, -1.2); entryDoor.scale.setScalar(.72);
  const portalGlow = roundedBox(1.72, 2.5, .16, .19, '#4a3428');
  portalGlow.position.set(0, 1.27, -.04);
  const frame = roundedBox(1.58, 2.36, .28, .16, '#f587bd', { roughness: .48 });
  frame.position.set(0, 1.23, .04);
  const door = roundedBox(1.28, 2.08, .2, .12, '#f7a9cf', { roughness: .7 });
  door.position.set(0, 1.17, .2);
  const upperPanel = roundedBox(.93, .68, .055, .1, '#ef91c2'); upperPanel.position.set(0, 1.65, .32);
  const lowerPanel = roundedBox(.93, .72, .055, .1, '#ef91c2'); lowerPanel.position.set(0, .74, .32);
  const insetUpper = roundedBox(.72, .47, .025, .08, '#f8b9d9'); insetUpper.position.set(0, 1.65, .36);
  const insetLower = roundedBox(.72, .5, .025, .08, '#f8b9d9'); insetLower.position.set(0, .74, .36);
  const knobBase = new THREE.Mesh(new THREE.CylinderGeometry(.12, .12, .07, 20), new THREE.MeshToonMaterial({ color: '#c88a24' }));
  knobBase.rotation.x = Math.PI / 2; knobBase.position.set(.43, 1.15, .37);
  const knob = new THREE.Mesh(new THREE.SphereGeometry(.105, 18, 12), new THREE.MeshToonMaterial({ color: '#ffd064' }));
  knob.position.set(.43, 1.15, .43);
  const header = roundedBox(1.18, .34, .18, .12, '#fff0f8'); header.position.set(0, 2.57, .1);
  const paw = new THREE.Mesh(new THREE.SphereGeometry(.11, 14, 10), material('#ef78b0')); paw.scale.set(1.18, .9, .45); paw.position.set(0, 2.57, .22);
  const step = roundedBox(1.85, .14, .62, .12, '#f8c8df'); step.position.set(0, .08, .18);
  entryDoor.add(portalGlow, frame, door, upperPanel, lowerPanel, insetUpper, insetLower, knobBase, knob, header, paw, step);
  entryDoor.traverse((object) => { object.userData.plazaDoor = true; if (object.isMesh) { object.castShadow = true; object.receiveShadow = true; } });
  // Plaza remains available in the app, but its in-scene entrance is hidden.
  entryDoor.visible = false;
  scene.add(entryDoor);

  function makeChunk(cx, cz) {
    const group = new THREE.Group(); group.position.set(ORIGIN.x + cx * ROOM, 0, ORIGIN.z + cz * ROOM);
    const chunkSeed = hash(`${cx}:${cz}`);
    // 分块仅用于回收性能；每块使用完全一致且轻微重叠的地面，视觉上是一座连续中庭。
    group.add(box(ROOM + .08, .1, ROOM + .08, '#eadbc8'));

    const rug = new THREE.Mesh(
      new THREE.CircleGeometry(1.25 + (chunkSeed % 4) * .12, 28),
      material(palette[chunkSeed % palette.length])
    );
    rug.rotation.x = -Math.PI / 2;
    rug.position.set(((chunkSeed >> 3) % 5 - 2) * .55, .058, ((chunkSeed >> 6) % 5 - 2) * .48);
    rug.scale.y = .72;
    group.add(rug);

    // 家具按照稳定种子错落摆放，避免每九米出现重复“房间”。
    const offsetX = ((chunkSeed >> 5) % 5 - 2) * .42;
    const offsetZ = ((chunkSeed >> 9) % 5 - 2) * .38;
    const variant = chunkSeed % 4;
    if (variant === 0 || (cx === 0 && cz === 0)) {
      const tree = new THREE.Group(); tree.position.set(-2.25 + offsetX, .05, -1.4 + offsetZ);
      for (let i = 0; i < 3; i++) {
        const post = new THREE.Mesh(new THREE.CylinderGeometry(.17, .2, 1.05, 10), material('#b68a61'));
        post.position.set(i % 2, .55 + i * .72, 0); tree.add(post);
        const pad = new THREE.Mesh(new THREE.CylinderGeometry(.72, .72, .13, 16), material(i % 2 ? '#d7a7b7' : '#9fc2bb'));
        pad.position.set(i % 2, 1.05 + i * .72, 0); tree.add(pad);
      }
      group.add(tree);
    } else if (variant === 1) {
      const hammock = box(1.9, .12, 1.2, '#d7a7b7');
      hammock.position.set(1.65 + offsetX, 1.08, .8 + offsetZ); hammock.rotation.z = .07; group.add(hammock);
      for (const x of [-.78, .78]) { const leg = box(.12, 1.05, .12, '#a47757'); leg.position.set(1.65 + offsetX + x, .52, .8 + offsetZ); group.add(leg); }
    } else if (variant === 2) {
      const scratch = new THREE.Mesh(new THREE.CylinderGeometry(.24, .3, 1.45, 12), material('#caa876'));
      scratch.position.set(2.1 + offsetX, .77, -1.15 + offsetZ); group.add(scratch);
      const top = new THREE.Mesh(new THREE.CylinderGeometry(.58, .58, .12, 18), material('#9fc2bb'));
      top.position.set(2.1 + offsetX, 1.5, -1.15 + offsetZ); group.add(top);
    } else {
      const crate = box(1.18, .74, .98, '#cf9a68'); crate.position.set(-1.7 + offsetX, .37, 1.35 + offsetZ); group.add(crate);
      const cushion = new THREE.Mesh(new THREE.CylinderGeometry(.62, .68, .18, 18), material('#99b8cf'));
      cushion.position.set(.7 + offsetX, .14, -.6 + offsetZ); group.add(cushion);
    }
    world.add(group); chunks.set(`${cx},${cz}`, group);
  }

  function updateChunks() {
    const cx = Math.round((controls.target.x - ORIGIN.x) / ROOM), cz = Math.round((controls.target.z - ORIGIN.z) / ROOM);
    const key = `${cx},${cz}`; if (key === lastChunk) return; lastChunk = key;
    const wanted = new Set(); for (let x = cx - 1; x <= cx + 1; x++) for (let z = cz - 1; z <= cz + 1; z++) { const k = `${x},${z}`; wanted.add(k); if (!chunks.has(k)) makeChunk(x, z); }
    for (const [k, chunk] of chunks) if (!wanted.has(k)) { world.remove(chunk); chunk.traverse(o => { o.geometry?.dispose?.(); o.material?.dispose?.(); }); chunks.delete(k); }
    if (Math.abs(cx) + Math.abs(cz) > 1) postMessage('plazaLoadMoreRequested', { chunkX: cx, chunkZ: cz });
  }

  function rebuildCats() {
    for (const cat of cats.values()) {
      world.remove(cat);
      cat.traverse((item) => {
        item.geometry?.dispose?.();
        const materials = Array.isArray(item.material) ? item.material : item.material ? [item.material] : [];
        materials.forEach((entry) => { entry.map?.dispose?.(); entry.dispose?.(); });
      });
    }
    cats.clear();
    for (const shadow of catShadows.values()) {
      world.remove(shadow); shadow.geometry.dispose(); shadow.material.dispose();
    }
    catShadows.clear();
    for (const label of labels.values()) label.remove(); labels.clear();
    const orderedRecords = [...records].sort((a, b) => Number(b.isSelf) - Number(a.isSelf));
    orderedRecords.slice(0, 12).forEach((record, index) => {
      const cat = index < 4 ? customizedCat(record, getBaseParams()) : simpleCat(record, index);
      const angle = index * 2.399; const radius = 1.2 + Math.sqrt(index) * 1.18;
      cat.position.set(ORIGIN.x + Math.cos(angle) * radius, .12, ORIGIN.z + Math.sin(angle) * radius); cat.rotation.y = -angle + Math.PI / 2;
      if (record.isSelf) cat.position.set(ORIGIN.x, .12, ORIGIN.z + .8);
      cat.userData.plazaBaseRotationY = cat.rotation.y;
      const pose = record.appearance?.pose ?? (record.isSelf ? getBaseParams().pose : 'standing');
      const bodyScale = THREE.MathUtils.clamp(Number(record.appearance?.chubbiness) || 1.25, .8, 2.1);
      const poseShape = pose === 'sideFlat' ? [1.45, .72] : pose === 'banana' ? [1.28, .72] : pose === 'biped' ? [.7, .72] : pose === 'loaf' || pose === 'containerCrouch' ? [1.05, .9] : [.88, 1.05];
      const catShadow = new THREE.Mesh(
        new THREE.CircleGeometry(.72 * Math.sqrt(bodyScale), 30),
        new THREE.MeshBasicMaterial({ color: '#644d43', transparent: true, opacity: .18, depthWrite: false, side: THREE.DoubleSide })
      );
      catShadow.rotation.x = -Math.PI / 2;
      catShadow.scale.set(poseShape[0], poseShape[1], 1);
      catShadow.position.set(cat.position.x, .114, cat.position.z);
      catShadow.renderOrder = 2; catShadow.raycast = () => {};
      world.add(catShadow); catShadows.set(record.id, catShadow);
      world.add(cat); cats.set(record.id, cat);
      const label = document.createElement('button'); label.className = 'plaza-cat-label'; label.dataset.id = record.id;
      label.innerHTML = `<strong>${record.catName || '小猫'}</strong><span>${record.trackTitle || '正在发呆'}</span>`;
      label.addEventListener('click', () => postMessage('plazaCatSelected', { id: record.id })); document.body.appendChild(label); labels.set(record.id, label);
    });
  }

  function setActive(next) {
    if (active === next) return; active = next; world.visible = active; entryDoor.visible = false;
    hiddenObjects.forEach(object => { if (object) object.visible = !active; });
    if (active) { savedCamera = { position: camera.position.clone(), target: controls.target.clone() }; camera.position.set(ORIGIN.x + 6.5, 5.8, ORIGIN.z + 8); controls.target.set(ORIGIN.x, .8, ORIGIN.z); controls.enablePan = true; controls.minDistance = 2.3; controls.maxDistance = 16; controls.update(); updateChunks(); rebuildSharedToys(); rebuildCats(); lastPhysicsTime = 0; }
    else { draggedToy = null; controls.enabled = true; canvas.style.cursor = ''; for (const label of labels.values()) label.remove(); labels.clear(); if (savedCamera) { camera.position.copy(savedCamera.position); controls.target.copy(savedCamera.target); } controls.minDistance = 1.2; controls.maxDistance = 40; controls.update(); }
  }

  function eventPointer(event) { const rect = canvas.getBoundingClientRect(); pointer.set(((event.clientX - rect.left) / rect.width) * 2 - 1, -((event.clientY - rect.top) / rect.height) * 2 + 1); raycaster.setFromCamera(pointer, camera); }
  function handlePointer(event) {
    eventPointer(event);
    if (active) {
      const toyHit = raycaster.intersectObjects(plazaToys.children, true)[0];
      if (toyHit) {
        let root = toyHit.object;
        while (root.parent && root.parent !== plazaToys) root = root.parent;
        const body = root.userData.plazaBody;
        if (body) {
          draggedToy = { root, body, pointerId: event.pointerId };
          body.type = CANNON.Body.KINEMATIC; body.mass = 0; body.velocity.setZero(); body.angularVelocity.setZero(); body.updateMassProperties();
          dragPlane.constant = -Math.max(.3, toyHit.point.y);
          controls.enabled = false; canvas.style.cursor = 'grabbing';
          try { canvas.setPointerCapture(event.pointerId); } catch { /* synthetic pointer */ }
          return true;
        }
      }
      const hit = raycaster.intersectObjects([...cats.values()], true).find(item => item.object.userData.plazaCatID);
      if (hit) { postMessage('plazaCatSelected', { id: hit.object.userData.plazaCatID }); return true; }
    }
    return false;
  }
  function handlePointerMove(event) {
    if (!draggedToy || event.pointerId !== draggedToy.pointerId) return false;
    eventPointer(event);
    if (raycaster.ray.intersectPlane(dragPlane, dragPoint)) {
      draggedToy.body.position.set(dragPoint.x, Math.max(dragPoint.y, .28), dragPoint.z);
      draggedToy.body.velocity.setZero(); draggedToy.body.angularVelocity.setZero();
    }
    return true;
  }
  function handlePointerUp(event) {
    if (!draggedToy || event.pointerId !== draggedToy.pointerId) return false;
    draggedToy.body.type = CANNON.Body.DYNAMIC; draggedToy.body.mass = .3; draggedToy.body.updateMassProperties(); draggedToy.body.wakeUp();
    draggedToy = null; controls.enabled = true; canvas.style.cursor = '';
    return true;
  }
  function setRecords(next) { records = Array.isArray(next) ? next : []; if (active) rebuildCats(); }
  function update(time) {
    if (!active) return; controls.target.y = THREE.MathUtils.clamp(controls.target.y, .35, 2.4); camera.position.y = THREE.MathUtils.clamp(camera.position.y, 1.1, 9); updateChunks();
    const dt = lastPhysicsTime ? Math.min(time - lastPhysicsTime, 1 / 20) : 1 / 60; lastPhysicsTime = time;
    deviceKickCooldown = Math.max(0, deviceKickCooldown - dt);
    const risingImpact = deviceImpact > lastDeviceImpact + .075;
    plazaToyEntries.forEach(({ body, radius }, index) => {
      if (body.type !== CANNON.Body.DYNAMIC) return;
      const mass = Math.max(body.mass, .08);
      body.applyForce(new CANNON.Vec3(deviceWobble * mass * 18, 0, -deviceWobble * mass * 2.2), body.position);
      body.torque.x += deviceWobble * mass * 2.6;
      body.torque.z -= deviceWobble * mass * 5.1;
      if (risingImpact && deviceKickCooldown <= 0) {
        body.applyImpulse(
          new CANNON.Vec3(deviceWobble * mass * .85, mass * (.68 + deviceImpact * 1.12), (index % 2 ? -1 : 1) * mass * .2),
          new CANNON.Vec3(body.position.x, body.position.y + radius * .3, body.position.z)
        );
      }
      if (Math.abs(deviceWobble) > .08 || deviceImpact > .08) body.wakeUp();
    });
    if (risingImpact && deviceKickCooldown <= 0) deviceKickCooldown = .18;
    lastDeviceImpact = deviceImpact;
    physics.step(1 / 60, dt, 3);
    plazaToyEntries.forEach(({ clone, body, radius, shadow, shadowProfile, visualYOffset = 0 }) => {
      // 主场景玩具的根节点原点就是刚体中心；不能再次减半径，否则会埋入地面。
      clone.position.set(body.position.x, body.position.y + visualYOffset, body.position.z);
      clone.quaternion.set(body.quaternion.x, body.quaternion.y, body.quaternion.z, body.quaternion.w);
      const lift = Math.max(0, body.position.y - radius - .1);
      const shadowScale = THREE.MathUtils.clamp(1 - lift * .32, .55, 1);
      shadow.position.set(body.position.x, .112, body.position.z);
      shadow.scale.set(shadowProfile[0] * shadowScale, shadowProfile[1] * shadowScale, 1);
      shadow.material.opacity = THREE.MathUtils.clamp(.2 - lift * .055, .055, .2);
    });
    deviceImpact *= .88;
    for (const [id, cat] of cats) { const deformation = Math.min(Math.abs(deviceWobble) * .16 + deviceImpact * .22, .29); cat.rotation.y = cat.userData.plazaBaseRotationY + deviceWobble * .31; cat.scale.set(1 + deformation, 1 - deformation * .56, 1 - deformation * .23); cat.position.y = .12 + Math.sin(time * 1.8 + hash(id)) * .025; const catShadow = catShadows.get(id); if (catShadow) catShadow.position.set(cat.position.x, .114, cat.position.z); const label = labels.get(id); if (!label) continue; const p = cat.position.clone(); p.y += cat.userData.plazaFullCat ? 2.15 : 1.8; p.project(camera); const visible = p.z < 1 && Math.abs(p.x) < 1.05 && Math.abs(p.y) < 1.05; label.style.display = visible ? '' : 'none'; label.style.transform = `translate(-50%,-50%) translate(${(p.x * .5 + .5) * innerWidth}px,${(-p.y * .5 + .5) * innerHeight}px)`; }
  }
  function setDeviceWobble(lateral, impact) { deviceWobble = THREE.MathUtils.clamp(lateral || 0, -1, 1); deviceImpact = Math.max(deviceImpact, THREE.MathUtils.clamp(impact || 0, 0, 1)); }
  return { setActive, setRecords, setDeviceWobble, handlePointer, handlePointerMove, handlePointerUp, update, get active() { return active; } };
}
