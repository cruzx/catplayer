import * as THREE from 'three';

const anchorWorld = new THREE.Vector3();
const anchorScreen = new THREE.Vector3();

function randomBetween(min, max) {
  return min + Math.random() * (max - min);
}

export function createMeowFloatController({ viewport, camera, getCat, getCats, isEnabled }) {
  let elapsed = 0;
  let nextAt = randomBetween(9, 12);
  let nextCatIndex = 0;
  const active = [];

  function visibleCats() {
    const cats = getCats?.() ?? [getCat?.()];
    return cats.filter((cat) => cat?.visible && cat.userData.muzzle);
  }

  function spawn(requestedCat = null) {
    const cats = visibleCats();
    if (!cats.length) return false;
    const cat = requestedCat && cats.includes(requestedCat)
      ? requestedCat
      : cats[nextCatIndex++ % cats.length];
    if (!cat?.visible || !cat.userData.muzzle) return false;
    const element = document.createElement('span');
    element.className = 'meow-float';
    element.textContent = 'MEOW';
    element.setAttribute('aria-hidden', 'true');
    viewport.appendChild(element);
    active.push({
      element,
      cat,
      age: 0,
      duration: randomBetween(1.75, 2.25),
      drift: randomBetween(-18, 18),
      phase: randomBetween(0, Math.PI * 2),
      rotation: randomBetween(-7, 7),
    });
    return true;
  }

  function position(item) {
    const mouth = item.cat.userData.muzzle;
    anchorWorld.copy(mouth);
    anchorWorld.y += (item.cat.userData.hr ?? 0.42) * 0.06;
    anchorWorld.z += (item.cat.userData.hr ?? 0.42) * 0.24;
    item.cat.localToWorld(anchorWorld);
    anchorScreen.copy(anchorWorld).project(camera);
    const visible = anchorScreen.z >= -1 && anchorScreen.z <= 1;
    if (!visible) return false;

    const progress = Math.min(item.age / item.duration, 1);
    const fadeIn = Math.min(progress / 0.12, 1);
    const fadeOut = Math.min((1 - progress) / 0.34, 1);
    const opacity = Math.max(0, Math.min(fadeIn, fadeOut));
    const x = (anchorScreen.x * 0.5 + 0.5) * viewport.clientWidth
      + Math.sin(progress * Math.PI * 2 + item.phase) * 5
      + item.drift * progress;
    const y = (-anchorScreen.y * 0.5 + 0.5) * viewport.clientHeight
      - 12
      - progress * 82;
    const scale = 0.82 + progress * 0.2;
    item.element.style.left = `${x.toFixed(1)}px`;
    item.element.style.top = `${y.toFixed(1)}px`;
    item.element.style.opacity = opacity.toFixed(3);
    item.element.style.transform = `translate(-50%, -50%) scale(${scale.toFixed(3)}) rotate(${item.rotation.toFixed(1)}deg)`;
    return true;
  }

  function update(dt) {
    elapsed += dt;
    if (isEnabled() && elapsed >= nextAt) {
      spawn();
      // Rotate through all visible cats. With three cats this gives each one a
      // MEOW roughly every 27–39 seconds without simultaneous text bursts.
      nextAt = elapsed + randomBetween(9, 13);
    }
    for (let index = active.length - 1; index >= 0; index--) {
      const item = active[index];
      item.age += dt;
      if (item.age >= item.duration || !position(item)) {
        item.element.remove();
        active.splice(index, 1);
      }
    }
    viewport.dataset.meowFloatCount = String(active.length);
  }

  function showNow(catIndex = 0) {
    const cats = visibleCats();
    nextAt = elapsed + randomBetween(9, 13);
    return spawn(cats[catIndex] ?? cats[0]);
  }

  return { update, showNow };
}
