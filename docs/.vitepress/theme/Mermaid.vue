<script setup lang="ts">
// Draws one Mermaid diagram from a ```mermaid block. The library is loaded only on pages that have one.
import { onMounted, ref, watch } from 'vue'
import { useData } from 'vitepress'

const props = defineProps<{ code: string; id: string }>()
const { isDark } = useData()
const svg = ref('')
const failed = ref(false)
const minWidth = ref('0')
const source = decodeURIComponent(props.code)

async function draw() {
  try {
    const { default: mermaid } = await import('mermaid')
    mermaid.initialize({
      startOnLoad: false,
      securityLevel: 'strict',
      theme: isDark.value ? 'dark' : 'default',
    })
    const name = `${props.id}-${isDark.value ? 'dark' : 'light'}`
    const drawn = (await mermaid.render(name, source)).svg
    // A wide diagram scrolls sideways instead of shrinking until nobody can read it.
    const width = Number(/viewBox="[\d.-]+ [\d.-]+ ([\d.]+)/.exec(drawn)?.[1] ?? 0)
    minWidth.value = `${Math.round(width * 0.75)}px`
    svg.value = drawn
    failed.value = false
  } catch {
    failed.value = true
  }
}

// The diagram alone in a new tab, for the wide ones.
function openFull() {
  const page = new Blob([svg.value], { type: 'image/svg+xml' })
  const url = URL.createObjectURL(page)
  window.open(url, '_blank', 'noopener')
  setTimeout(() => URL.revokeObjectURL(url), 60000)
}

onMounted(draw)
watch(isDark, draw)
</script>

<template>
  <div v-if="svg && !failed" class="mermaid-box">
    <div class="mermaid-diagram" :style="{ '--diagram-min-width': minWidth }" v-html="svg" />
    <button type="button" class="mermaid-open" @click="openFull">Open full size</button>
  </div>
  <pre v-else class="mermaid-source"><code>{{ source }}</code></pre>
</template>

<style scoped>
.mermaid-diagram {
  margin: 16px 0;
  overflow-x: auto;
}
.mermaid-diagram :deep(svg) {
  display: block;
  margin: 0 auto;
  height: auto;
  min-width: var(--diagram-min-width);
}
.mermaid-open {
  font-size: 13px;
  color: var(--vp-c-brand-1);
}
.mermaid-source {
  overflow-x: auto;
  font-size: 13px;
}
</style>
