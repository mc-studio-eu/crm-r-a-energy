<script setup lang="ts">
import logoUrl from '~/public/images/logo.svg?url'

useHead({ bodyAttrs: { class: 'study-generator-page' } })
type EnergyKind = 'electricity' | 'gas' | 'both'
type ElecTariff = 'base' | 'hphc'
type C4TariffKey = 'hph' | 'hch' | 'hpe' | 'hce'

interface EnergyInput {
  reference: string
  meter: string
  power: number | null
  consumption: number | null
  currentSupplier: string
  endDate: string
  currentPrice: number | null
  currentSubscription: number | null
  newSupplier: string
  newPrice: number | null
  newSubscription: number | null
  horizon: number | null
}

interface ElectricityInput extends EnergyInput {
  tariff: ElecTariff
  consumptionHp: number | null
  consumptionHc: number | null
  currentPriceHp: number | null
  currentPriceHc: number | null
  newPriceHp: number | null
  newPriceHc: number | null
  c4Consumptions: Record<C4TariffKey, number | null>
  c4CurrentPrices: Record<C4TariffKey, number | null>
  c4NewPrices: Record<C4TariffKey, number | null>
}

interface EnergyResult {
  type: 'electricity' | 'gas'
  title: string
  referenceLabel: string
  reference: string
  meter: string
  power: number
  consumption: number
  currentSupplier: string
  endDate: string
  currentPrice: number
  currentSubscription: number
  newSupplier: string
  newPrice: number
  newSubscription: number
  horizon: number
  currentAnnual: number
  newAnnual: number
  currentHorizon: number
  newHorizon: number
  yearlySaving: number
  horizonSaving: number
  savingPercent: number
  currentPriceLabel: string
  priceLabel: string
  currentPriceLines: string[]
  priceLines: string[]
}

interface CompanySuggestion {
  name: string
  siret: string
  siren: string
  address: string
  city: string
}

const today = new Date().toISOString().slice(0, 10)

useSeoMeta({
  title: 'Générateur d’étude PDF - R&A Energy',
  description: 'Page interne R&A Energy pour générer une étude comparative énergie au format PDF.',
  robots: 'noindex, nofollow'
})

const energyKind = ref<EnergyKind>('electricity')
const generated = ref(false)
const pdlError = ref('')
const pceError = ref('')
const companyLoading = ref(false)
const companySearchOpen = ref(false)
const companySuggestions = ref<CompanySuggestion[]>([])
const companySearchError = ref('')
let companySearchTimer: ReturnType<typeof setTimeout> | null = null
let companySearchController: AbortController | null = null
let suppressCompanySearchCount = 0

const client = reactive({
  company: '',
  siret: '',
  address: '',
  contact: ''
})

const c4TariffPeriods: Array<{ key: C4TariffKey, label: string, hint: string }> = [
  { key: 'hph', label: 'HPH', hint: 'Heures pleines hiver' },
  { key: 'hch', label: 'HCH', hint: 'Heures creuses hiver' },
  { key: 'hpe', label: 'HPE', hint: 'Heures pleines été' },
  { key: 'hce', label: 'HCE', hint: 'Heures creuses été' }
]

const electricity = reactive<ElectricityInput>({
  reference: '',
  meter: 'C5',
  power: null,
  consumption: null,
  currentSupplier: '',
  endDate: '',
  currentPrice: null,
  currentSubscription: null,
  newSupplier: '',
  newPrice: null,
  newSubscription: null,
  horizon: 36,
  tariff: 'base',
  consumptionHp: null,
  consumptionHc: null,
  currentPriceHp: null,
  currentPriceHc: null,
  newPriceHp: null,
  newPriceHc: null,
  c4Consumptions: {
    hph: null,
    hch: null,
    hpe: null,
    hce: null
  },
  c4CurrentPrices: {
    hph: null,
    hch: null,
    hpe: null,
    hce: null
  },
  c4NewPrices: {
    hph: null,
    hch: null,
    hpe: null,
    hce: null
  }
})

const gas = reactive<EnergyInput>({
  reference: '',
  meter: 'T2',
  power: null,
  consumption: null,
  currentSupplier: '',
  endDate: '',
  currentPrice: null,
  currentSubscription: null,
  newSupplier: '',
  newPrice: null,
  newSubscription: null,
  horizon: 36
})

const {
  data: fournisseurs,
  status: supplierStatus,
  error: supplierError,
  refresh: refreshSuppliers
} = await useFournisseurs()
const supplierOptions = computed(() => fournisseurs.value.filter(supplier => supplier.actif))

// Le code reste stable si un nom change ; une offre désactivée doit être rechoisie.
watch(supplierOptions, suppliers => {
  const activeCodes = new Set(suppliers.map(supplier => supplier.code))
  for (const input of [electricity, gas]) {
    if (input.newSupplier && !activeCodes.has(input.newSupplier)) input.newSupplier = ''
  }
})

// Le paramétrage s’ouvre dans un autre onglet pour conserver l’étude en cours.
const refreshSuppliersOnReturn = () => {
  if (document.visibilityState === 'visible') void refreshSuppliers()
}
onMounted(() => document.addEventListener('visibilitychange', refreshSuppliersOnReturn))


const buildAddress = (siege: any) => {
  if (!siege) return ''
  const directAddress = typeof siege.adresse === 'string' ? siege.adresse.trim() : ''
  if (directAddress) return directAddress

  return [
    siege.numero_voie,
    siege.type_voie,
    siege.libelle_voie,
    siege.code_postal,
    siege.libelle_commune
  ].filter(Boolean).join(' ').trim()
}

const mapCompanySuggestion = (item: any): CompanySuggestion => ({
  name: (item.nom_complet || item.nom_raison_sociale || item.unite_legale?.denomination || 'Entreprise sans nom').trim(),
  siret: item.siege?.siret || item.siret || '',
  siren: item.siren || '',
  address: buildAddress(item.siege),
  city: item.siege?.libelle_commune || ''
})

const searchCompanies = async (query: string) => {
  const trimmed = query.trim()
  if (trimmed.length < 3) {
    companySuggestions.value = []
    companySearchOpen.value = false
    companySearchError.value = ''
    return
  }

  companySearchController?.abort()
  companySearchController = new AbortController()
  companyLoading.value = true
  companySearchError.value = ''

  try {
    const data = await $fetch<{ results?: any[] }>('https://recherche-entreprises.api.gouv.fr/search', {
      query: {
        q: trimmed,
        page: 1,
        per_page: 8
      },
      signal: companySearchController.signal
    })

    companySuggestions.value = (data.results || []).map(mapCompanySuggestion).filter(item => item.name || item.siret)
    companySearchOpen.value = companySuggestions.value.length > 0
  } catch (error: any) {
    if (error?.name !== 'AbortError') {
      companySearchError.value = 'Recherche entreprise indisponible pour le moment.'
      companySuggestions.value = []
      companySearchOpen.value = true
    }
  } finally {
    companyLoading.value = false
  }
}

const scheduleCompanySearch = (query: string) => {
  if (companySearchTimer) clearTimeout(companySearchTimer)
  companySearchTimer = setTimeout(() => searchCompanies(query), 320)
}

const selectCompany = (suggestion: CompanySuggestion) => {
  suppressCompanySearchCount = 2
  if (companySearchTimer) clearTimeout(companySearchTimer)
  companySearchController?.abort()
  client.company = suggestion.name
  client.siret = suggestion.siret || suggestion.siren
  client.address = suggestion.address
  companySearchOpen.value = false
  companySuggestions.value = []
  companyLoading.value = false
}

watch(() => client.company, value => {
  if (generated.value) return
  if (suppressCompanySearchCount > 0) {
    suppressCompanySearchCount -= 1
    return
  }
  scheduleCompanySearch(value)
})

watch(() => client.siret, value => {
  if (generated.value) return
  if (suppressCompanySearchCount > 0) {
    suppressCompanySearchCount -= 1
    return
  }
  const digits = value.replace(/\D/g, '')
  if (digits.length >= 3) scheduleCompanySearch(digits)
})

const formatCurrency = (value: number, digits = 2) =>
  new Intl.NumberFormat('fr-FR', {
    style: 'currency',
    currency: 'EUR',
    minimumFractionDigits: digits,
    maximumFractionDigits: digits
  }).format(Number.isFinite(value) ? value : 0)

const formatNumber = (value: number, digits = 2) =>
  new Intl.NumberFormat('fr-FR', {
    minimumFractionDigits: digits,
    maximumFractionDigits: digits
  }).format(Number.isFinite(value) ? value : 0)

const parseNumber = (value: number | null) => Number(value || 0)
const annualCost = (price: number, consumption: number, subscription: number) => price * consumption + subscription
const horizonCost = (annual: number, months: number) => annual * (months / 12)
const sumC4Consumption = (consumptions: Record<C4TariffKey, number | null>) =>
  c4TariffPeriods.reduce((sum, period) => sum + parseNumber(consumptions[period.key]), 0)

const c4AnnualCost = (
  consumptions: Record<C4TariffKey, number | null>,
  prices: Record<C4TariffKey, number | null>,
  subscription: number
) =>
  c4TariffPeriods.reduce(
    (sum, period) => sum + parseNumber(consumptions[period.key]) * parseNumber(prices[period.key]),
    subscription
  )

const weightedC4Price = (
  consumptions: Record<C4TariffKey, number | null>,
  prices: Record<C4TariffKey, number | null>
) => {
  const totalConsumption = sumC4Consumption(consumptions)
  if (totalConsumption <= 0) return 0
  const energyCost = c4TariffPeriods.reduce(
    (sum, period) => sum + parseNumber(consumptions[period.key]) * parseNumber(prices[period.key]),
    0
  )
  return energyCost / totalConsumption
}

const formatC4PriceLabel = (prices: Record<C4TariffKey, number | null>) =>
  c4TariffPeriods
    .map(period => `${period.label} ${formatCurrency(parseNumber(prices[period.key]))}`)
    .join(' · ')

const formatC4PriceLines = (prices: Record<C4TariffKey, number | null>) =>
  c4TariffPeriods.map(period => `${period.label} ${formatCurrency(parseNumber(prices[period.key]))}`)

const formatDate = (value: string) => {
  if (!value) return 'à l’échéance du contrat actuel'
  return new Intl.DateTimeFormat('fr-FR', { day: '2-digit', month: 'long', year: 'numeric' }).format(new Date(`${value}T00:00:00`))
}

const cleanFilenamePart = (value: string) =>
  value
    .normalize('NFD')
    .replace(/[\u0300-\u036f]/g, '')
    .replace(/[^a-zA-Z0-9 -]/g, '')
    .replace(/\s+/g, ' ')
    .trim()
    .slice(0, 70)

const validateReference = (value: string, label: string) => {
  const digits = value.replace(/\D/g, '')
  if (!digits) return ''
  if (digits.length === 14) return ''
  return `${label} doit contenir exactement 14 chiffres.`
}

const buildResult = (type: 'electricity' | 'gas', source: ElectricityInput | EnergyInput): EnergyResult => {
  let consumption = parseNumber(source.consumption)
  let currentPrice = parseNumber(source.currentPrice)
  const currentSubscription = parseNumber(source.currentSubscription)
  const newSubscription = parseNumber(source.newSubscription)
  const horizon = parseNumber(source.horizon) || 36
  let newPrice = parseNumber(source.newPrice)
  let priceLabel = `${formatCurrency(newPrice)} / MWh`
  let currentPriceLabel = `${formatCurrency(currentPrice)} / MWh`
  let priceLines = [priceLabel]
  let currentPriceLines = [currentPriceLabel]
  let currentAnnual = annualCost(currentPrice, consumption, currentSubscription)
  let newAnnual = annualCost(newPrice, consumption, newSubscription)

  if (type === 'electricity' && 'tariff' in source) {
    if (source.meter === 'C4') {
      consumption = sumC4Consumption(source.c4Consumptions)
      currentPrice = weightedC4Price(source.c4Consumptions, source.c4CurrentPrices)
      newPrice = weightedC4Price(source.c4Consumptions, source.c4NewPrices)
      currentPriceLabel = formatC4PriceLabel(source.c4CurrentPrices)
      priceLabel = formatC4PriceLabel(source.c4NewPrices)
      currentPriceLines = formatC4PriceLines(source.c4CurrentPrices)
      priceLines = formatC4PriceLines(source.c4NewPrices)
      currentAnnual = c4AnnualCost(source.c4Consumptions, source.c4CurrentPrices, currentSubscription)
      newAnnual = c4AnnualCost(source.c4Consumptions, source.c4NewPrices, newSubscription)
    } else if (source.tariff === 'hphc') {
      const consumptionHp = parseNumber(source.consumptionHp)
      const consumptionHc = parseNumber(source.consumptionHc)
      const currentHp = parseNumber(source.currentPriceHp)
      const currentHc = parseNumber(source.currentPriceHc)
      const newHp = parseNumber(source.newPriceHp)
      const newHc = parseNumber(source.newPriceHc)
      consumption = consumptionHp + consumptionHc
      currentPrice = consumption > 0 ? ((currentHp * consumptionHp) + (currentHc * consumptionHc)) / consumption : 0
      newPrice = consumption > 0 ? ((newHp * consumptionHp) + (newHc * consumptionHc)) / consumption : 0
      currentAnnual = (currentHp * consumptionHp) + (currentHc * consumptionHc) + currentSubscription
      newAnnual = (newHp * consumptionHp) + (newHc * consumptionHc) + newSubscription
      currentPriceLabel = `HP ${formatCurrency(currentHp)} / MWh · HC ${formatCurrency(currentHc)} / MWh`
      priceLabel = `HP ${formatCurrency(newHp)} / MWh · HC ${formatCurrency(newHc)} / MWh`
      currentPriceLines = [currentPriceLabel]
      priceLines = [priceLabel]
    }
  }

  const currentHorizon = horizonCost(currentAnnual, horizon)
  const newHorizon = horizonCost(newAnnual, horizon)
  const yearlySaving = currentAnnual - newAnnual
  const horizonSaving = currentHorizon - newHorizon

  return {
    type,
    title: type === 'electricity' ? 'Électricité' : 'Gaz',
    referenceLabel: type === 'electricity' ? 'PDL' : 'PCE',
    reference: source.reference || 'Non renseigné',
    meter: source.meter,
    power: parseNumber(source.power),
    consumption,
    currentSupplier: source.currentSupplier || 'Fournisseur actuel',
    endDate: source.endDate,
    currentPrice,
    currentSubscription,
    newSupplier: supplierOptions.value.find(supplier => supplier.code === source.newSupplier)?.nom || 'Nouvelle offre',
    newPrice,
    newSubscription,
    horizon,
    currentAnnual,
    newAnnual,
    currentHorizon,
    newHorizon,
    yearlySaving,
    horizonSaving,
    savingPercent: currentAnnual > 0 ? (yearlySaving / currentAnnual) * 100 : 0,
    currentPriceLabel,
    priceLabel,
    currentPriceLines,
    priceLines
  }
}

// Le rapport est figé à sa génération, même si les référentiels sont ensuite modifiés.
const generatedResults = ref<EnergyResult[]>([])
const results = computed(() => generated.value ? generatedResults.value : [])

const totalCurrentAnnual = computed(() => results.value.reduce((sum, item) => sum + item.currentAnnual, 0))
const totalNewAnnual = computed(() => results.value.reduce((sum, item) => sum + item.newAnnual, 0))
const totalSaving = computed(() => results.value.reduce((sum, item) => sum + item.horizonSaving, 0))
const totalPercent = computed(() => totalCurrentAnnual.value > 0 ? ((totalCurrentAnnual.value - totalNewAnnual.value) / totalCurrentAnnual.value) * 100 : 0)
const earliestEndDate = computed(() => {
  const dates = results.value.map(item => item.endDate).filter(Boolean).sort()
  return dates[0] || ''
})

const submitStudy = () => {
  pdlError.value = energyKind.value !== 'gas' ? validateReference(electricity.reference, 'Le PDL') : ''
  pceError.value = energyKind.value !== 'electricity' ? validateReference(gas.reference, 'Le PCE') : ''
  if (pdlError.value || pceError.value) return

  const items: EnergyResult[] = []
  if (energyKind.value !== 'gas') items.push(buildResult('electricity', electricity))
  if (energyKind.value !== 'electricity') items.push(buildResult('gas', gas))
  generatedResults.value = items
  generated.value = true
  nextTick(() => window.scrollTo({ top: 0, behavior: 'smooth' }))
}

const resetStudy = () => {
  generated.value = false
  nextTick(() => window.scrollTo({ top: 0, behavior: 'smooth' }))
}

const printPdf = () => {
  const title = document.title
  const clientName = cleanFilenamePart(client.company || client.contact || 'Client')
  document.title = `${today} - ${clientName} - Etude comparative R&A Energy`
  window.print()
  setTimeout(() => {
    document.title = title
  }, 500)
}

onBeforeUnmount(() => {
  document.removeEventListener('visibilitychange', refreshSuppliersOnReturn)
  if (companySearchTimer) clearTimeout(companySearchTimer)
  companySearchController?.abort()
})
</script>

<template>
  <div class="study-page">
    <header class="study-header no-print">
      <NuxtLink to="/" class="brand">
        <img :src="logoUrl" alt="R&A Energy" class="brand-logo" />
        <span>
          <strong>R&A energy</strong>
          <small>Raison d'agir en énergie</small>
        </span>
      </NuxtLink>
      <NuxtLink to="/admin/referentiels#fournisseurs" target="_blank" rel="noopener" class="back-link">
        Paramétrer les fournisseurs ↗
      </NuxtLink>
    </header>

    <section v-if="!generated" class="workspace no-print">
      <div class="intro">
        <span class="eyebrow">Outil interne</span>
        <h1>Générateur d’étude comparative énergie</h1>
        <p>
          Remplissez les informations du client, les tarifs actuels et la meilleure offre négociée.
          L’étude finale peut ensuite être imprimée ou enregistrée en PDF.
        </p>
      </div>

      <div v-if="supplierStatus === 'pending'" class="supplier-notice" role="status">
        Chargement des fournisseurs…
      </div>
      <div v-else-if="supplierError" class="supplier-notice" role="alert">
        Impossible de charger les fournisseurs.
        <button type="button" class="supplier-retry" @click="refreshSuppliers()">Réessayer</button>
      </div>
      <p v-else-if="!supplierOptions.length" class="supplier-notice">
        Aucun fournisseur actif. Ajoutez ou activez un fournisseur dans
        <NuxtLink to="/admin/referentiels#fournisseurs" target="_blank" rel="noopener">les référentiels (nouvel onglet)</NuxtLink>.
      </p>

      <form class="study-form" @submit.prevent="submitStudy">
        <section class="panel">
          <div class="panel-heading">
            <span>01</span>
            <h2>Client</h2>
          </div>
          <div class="grid grid-2">
            <label class="field company-field">
              <span>Société</span>
              <input
                v-model="client.company"
                type="text"
                placeholder="ex. Boulangerie Martin"
                autocomplete="off"
                @focus="companySuggestions.length && (companySearchOpen = true)"
                @keydown.escape="companySearchOpen = false"
              >
              <div v-if="companyLoading || companySearchOpen" class="company-suggestions">
                <p v-if="companyLoading">Recherche en cours...</p>
                <p v-else-if="companySearchError">{{ companySearchError }}</p>
                <button
                  v-for="suggestion in companySuggestions"
                  v-else
                  :key="suggestion.siret || suggestion.siren"
                  type="button"
                  class="company-option"
                  @mousedown.prevent="selectCompany(suggestion)"
                  @click="selectCompany(suggestion)"
                >
                  <strong>{{ suggestion.name }}</strong>
                  <span>{{ suggestion.siret || suggestion.siren }}<template v-if="suggestion.city"> · {{ suggestion.city }}</template></span>
                  <small v-if="suggestion.address">{{ suggestion.address }}</small>
                </button>
              </div>
            </label>
            <label class="field company-field">
              <span>SIRET</span>
              <input
                v-model="client.siret"
                type="text"
                placeholder="ex. 123 456 789 00012"
                autocomplete="off"
                @focus="companySuggestions.length && (companySearchOpen = true)"
                @keydown.escape="companySearchOpen = false"
              >
            </label>
            <label class="field wide">
              <span>Adresse</span>
              <input v-model="client.address" type="text" placeholder="Rue, code postal, ville" autocomplete="off">
            </label>
            <label class="field">
              <span>Contact</span>
              <input v-model="client.contact" type="text" placeholder="Nom du contact" autocomplete="off">
            </label>
          </div>
        </section>

        <section class="panel">
          <div class="panel-heading">
            <span>02</span>
            <h2>Énergie étudiée</h2>
          </div>
          <div class="segmented">
            <label>
              <input v-model="energyKind" type="radio" value="electricity">
              <span>Électricité</span>
            </label>
            <label>
              <input v-model="energyKind" type="radio" value="gas">
              <span>Gaz</span>
            </label>
            <label>
              <input v-model="energyKind" type="radio" value="both">
              <span>Électricité + gaz</span>
            </label>
          </div>
        </section>

        <section v-if="energyKind !== 'gas'" class="panel">
          <div class="panel-heading">
            <span>03</span>
            <h2>Électricité</h2>
          </div>
          <div class="grid grid-3">
            <label class="field">
              <span>PDL</span>
              <input v-model="electricity.reference" :class="{ error: pdlError }" type="text" placeholder="14 chiffres" autocomplete="off">
              <small v-if="pdlError">{{ pdlError }}</small>
            </label>
            <label class="field">
              <span>Type de comptage</span>
              <select v-model="electricity.meter">
                <option>C5</option>
                <option>C4</option>
                <option>C3</option>
              </select>
            </label>
            <label class="field">
              <span>Puissance souscrite</span>
              <input v-model.number="electricity.power" type="number" min="0" step="1" placeholder="kVA">
            </label>
            <label v-if="electricity.meter !== 'C4' && electricity.tariff === 'base'" class="field">
              <span>Consommation annuelle</span>
              <input v-model.number="electricity.consumption" type="number" min="0" step="0.01" placeholder="MWh/an">
            </label>
            <label v-if="electricity.meter !== 'C4' && electricity.tariff === 'hphc'" class="field">
              <span>Consommation annuelle HP</span>
              <input v-model.number="electricity.consumptionHp" type="number" min="0" step="0.01" placeholder="MWh/an">
            </label>
            <label v-if="electricity.meter !== 'C4' && electricity.tariff === 'hphc'" class="field">
              <span>Consommation annuelle HC</span>
              <input v-model.number="electricity.consumptionHc" type="number" min="0" step="0.01" placeholder="MWh/an">
            </label>
            <label class="field">
              <span>Fournisseur actuel</span>
              <input v-model="electricity.currentSupplier" list="supplier-list" type="text" placeholder="ex. EDF">
            </label>
            <label class="field">
              <span>Fin de contrat</span>
              <input v-model="electricity.endDate" type="date" :min="today">
            </label>
            <label v-if="electricity.meter !== 'C4' && electricity.tariff === 'base'" class="field">
              <span>Prix actuel</span>
              <input v-model.number="electricity.currentPrice" type="number" min="0" step="0.01" placeholder="€/MWh">
            </label>
            <label v-if="electricity.meter !== 'C4' && electricity.tariff === 'hphc'" class="field">
              <span>Prix actuel HP</span>
              <input v-model.number="electricity.currentPriceHp" type="number" min="0" step="0.01" placeholder="€/MWh">
            </label>
            <label v-if="electricity.meter !== 'C4' && electricity.tariff === 'hphc'" class="field">
              <span>Prix actuel HC</span>
              <input v-model.number="electricity.currentPriceHc" type="number" min="0" step="0.01" placeholder="€/MWh">
            </label>
            <label class="field">
              <span>Abonnement actuel</span>
              <input v-model.number="electricity.currentSubscription" type="number" min="0" step="0.01" placeholder="€/an">
            </label>
            <label class="field">
              <span>Projection</span>
              <input v-model.number="electricity.horizon" type="number" min="12" step="1" placeholder="mois">
            </label>
          </div>

          <div v-if="electricity.meter === 'C4'" class="subpanel tariff-panel">
            <h3>Consommations annuelles de référence C4</h3>
            <p>Renseignez la consommation annuelle pour chacune des 4 périodes.</p>
            <div class="grid grid-4">
              <label v-for="period in c4TariffPeriods" :key="`consumption-${period.key}`" class="field">
                <span>Consommation {{ period.label }}</span>
                <input v-model.number="electricity.c4Consumptions[period.key]" type="number" min="0" step="0.01" placeholder="MWh/an">
                <small>{{ period.hint }}</small>
              </label>
            </div>
          </div>

          <div v-if="electricity.meter === 'C4'" class="subpanel tariff-panel">
            <h3>Tarifs actuels C4</h3>
            <p>Renseignez les 4 périodes tarifaires du contrat actuel.</p>
            <div class="grid grid-4">
              <label v-for="period in c4TariffPeriods" :key="`current-${period.key}`" class="field">
                <span>Prix MWh {{ period.label }}</span>
                <input v-model.number="electricity.c4CurrentPrices[period.key]" type="number" min="0" step="0.01" placeholder="€/MWh">
                <small>{{ period.hint }}</small>
              </label>
            </div>
          </div>

          <div class="subpanel">
            <h3>Nouvelle offre électricité</h3>
            <div v-if="electricity.meter !== 'C4'" class="segmented compact">
              <label>
                <input v-model="electricity.tariff" type="radio" value="base">
                <span>Base</span>
              </label>
              <label>
                <input v-model="electricity.tariff" type="radio" value="hphc">
                <span>HP / HC</span>
              </label>
            </div>
            <div class="grid grid-3">
              <label class="field">
                <span>Fournisseur retenu</span>
                <select v-model="electricity.newSupplier">
                  <option value="" disabled>Sélectionner un fournisseur</option>
                  <option v-for="supplier in supplierOptions" :key="`elec-new-${supplier.code}`" :value="supplier.code">
                    {{ supplier.nom }}
                  </option>
                </select>
              </label>
              <label v-if="electricity.meter !== 'C4' && electricity.tariff === 'base'" class="field">
                <span>Prix proposé</span>
                <input v-model.number="electricity.newPrice" type="number" min="0" step="0.01" placeholder="€/MWh">
              </label>
              <label v-if="electricity.meter !== 'C4' && electricity.tariff === 'hphc'" class="field">
                <span>Prix HP proposé</span>
                <input v-model.number="electricity.newPriceHp" type="number" min="0" step="0.01" placeholder="€/MWh">
              </label>
              <label v-if="electricity.meter !== 'C4' && electricity.tariff === 'hphc'" class="field">
                <span>Prix HC proposé</span>
                <input v-model.number="electricity.newPriceHc" type="number" min="0" step="0.01" placeholder="€/MWh">
              </label>
              <label class="field">
                <span>Abonnement proposé</span>
                <input v-model.number="electricity.newSubscription" type="number" min="0" step="0.01" placeholder="€/an">
              </label>
            </div>
            <div v-if="electricity.meter === 'C4'" class="tariff-panel-inner">
              <p>Renseignez les 4 périodes tarifaires de la nouvelle offre.</p>
              <div class="grid grid-4">
                <label v-for="period in c4TariffPeriods" :key="`new-${period.key}`" class="field">
                  <span>Prix MWh {{ period.label }}</span>
                  <input v-model.number="electricity.c4NewPrices[period.key]" type="number" min="0" step="0.01" placeholder="€/MWh">
                  <small>{{ period.hint }}</small>
                </label>
              </div>
            </div>
          </div>
        </section>

        <section v-if="energyKind !== 'electricity'" class="panel">
          <div class="panel-heading">
            <span>{{ energyKind === 'both' ? '04' : '03' }}</span>
            <h2>Gaz</h2>
          </div>
          <div class="grid grid-3">
            <label class="field">
              <span>PCE</span>
              <input v-model="gas.reference" :class="{ error: pceError }" type="text" placeholder="14 chiffres" autocomplete="off">
              <small v-if="pceError">{{ pceError }}</small>
            </label>
            <label class="field">
              <span>Type de comptage</span>
              <select v-model="gas.meter">
                <option>T1</option>
                <option>T2</option>
                <option>T3</option>
                <option>T4</option>
              </select>
            </label>
            <label class="field">
              <span>Puissance souscrite</span>
              <input v-model.number="gas.power" type="number" min="0" step="1" placeholder="kVA">
            </label>
            <label class="field">
              <span>Consommation annuelle</span>
              <input v-model.number="gas.consumption" type="number" min="0" step="0.01" placeholder="MWh/an">
            </label>
            <label class="field">
              <span>Fournisseur actuel</span>
              <input v-model="gas.currentSupplier" list="supplier-list" type="text" placeholder="ex. Engie">
            </label>
            <label class="field">
              <span>Fin de contrat</span>
              <input v-model="gas.endDate" type="date" :min="today">
            </label>
            <label class="field">
              <span>Prix actuel</span>
              <input v-model.number="gas.currentPrice" type="number" min="0" step="0.01" placeholder="€/MWh">
            </label>
            <label class="field">
              <span>Abonnement actuel</span>
              <input v-model.number="gas.currentSubscription" type="number" min="0" step="0.01" placeholder="€/an">
            </label>
            <label class="field">
              <span>Projection</span>
              <input v-model.number="gas.horizon" type="number" min="12" step="1" placeholder="mois">
            </label>
          </div>

          <div class="subpanel">
            <h3>Nouvelle offre gaz</h3>
            <div class="grid grid-3">
              <label class="field">
                <span>Fournisseur retenu</span>
                <select v-model="gas.newSupplier">
                  <option value="" disabled>Sélectionner un fournisseur</option>
                  <option v-for="supplier in supplierOptions" :key="`gaz-new-${supplier.code}`" :value="supplier.code">
                    {{ supplier.nom }}
                  </option>
                </select>
              </label>
              <label class="field">
                <span>Prix proposé</span>
                <input v-model.number="gas.newPrice" type="number" min="0" step="0.01" placeholder="€/MWh">
              </label>
              <label class="field">
                <span>Abonnement proposé</span>
                <input v-model.number="gas.newSubscription" type="number" min="0" step="0.01" placeholder="€/an">
              </label>
            </div>
          </div>
        </section>

        <datalist id="supplier-list">
          <option v-for="supplier in supplierOptions" :key="supplier.code" :value="supplier.nom" />
        </datalist>

        <div class="form-actions">
          <p>Les montants sont estimatifs, HT, hors taxes spécifiques et hors acheminement.</p>
          <button type="submit">Générer l’étude</button>
        </div>
      </form>
    </section>

    <section v-else class="report">
      <div class="report-actions no-print">
        <button type="button" class="secondary" @click="resetStudy">Modifier l’étude</button>
        <button type="button" @click="printPdf">Télécharger / imprimer en PDF</button>
      </div>

      <article class="report-sheet">
        <div class="cover">
          <img :src="logoUrl" alt="R&A Energy" class="cover-logo" />
          <div>
            <p class="report-kicker">Étude comparative</p>
            <h1>Contrats d’électricité et de gaz</h1>
            <p>Préparée par R&A Energy le {{ formatDate(today) }}</p>
          </div>
        </div>

        <section class="report-section">
          <div>
            <h2>Informations client</h2>
            <p>Profil utilisé pour le calcul de l’étude comparative.</p>
          </div>
          <div class="info-grid">
            <div class="info-card">
              <span>Client</span>
              <strong>{{ client.company || 'Non renseigné' }}</strong>
            </div>
            <div class="info-card">
              <span>SIRET</span>
              <strong>{{ client.siret || 'Non renseigné' }}</strong>
            </div>
            <div class="info-card wide">
              <span>Adresse</span>
              <strong>{{ client.address || 'Non renseignée' }}</strong>
            </div>
            <div class="info-card">
              <span>Contact</span>
              <strong>{{ client.contact || 'Non renseigné' }}</strong>
            </div>
          </div>
        </section>

        <section v-for="item in results" :key="item.type" class="report-section energy-report">
          <div class="section-title">
            <span>{{ item.title }}</span>
            <h2>Comparaison de l’offre actuelle et de la meilleure offre</h2>
          </div>

          <div class="tech-strip">
            <div><span>{{ item.referenceLabel }}</span><strong>{{ item.reference }}</strong></div>
            <div><span>Comptage</span><strong>{{ item.meter }}</strong></div>
            <div><span>Puissance</span><strong>{{ formatNumber(item.power, 0) }} kVA</strong></div>
            <div><span>Consommation</span><strong>{{ formatNumber(item.consumption) }} MWh/an</strong></div>
          </div>

          <div class="comparison-grid">
            <div class="comparison-card current">
              <span>Offre actuelle</span>
              <h3>{{ item.currentSupplier }}</h3>
              <dl>
                <div>
                  <dt>Prix MWh</dt>
                  <dd>
                    <ul v-if="item.currentPriceLines.length > 1" class="tariff-lines">
                      <li v-for="line in item.currentPriceLines" :key="`current-${item.type}-${line}`">{{ line }}</li>
                    </ul>
                    <template v-else>{{ item.currentPriceLabel }}</template>
                  </dd>
                </div>
                <div><dt>Abonnement</dt><dd>{{ formatCurrency(item.currentSubscription) }}/an</dd></div>
                <div><dt>Coût annuel</dt><dd>{{ formatCurrency(item.currentAnnual) }}</dd></div>
                <div><dt>Sur {{ item.horizon }} mois</dt><dd>{{ formatCurrency(item.currentHorizon, 0) }}</dd></div>
              </dl>
            </div>
            <div class="comparison-card best">
              <span>Nouvelle offre</span>
              <h3>{{ item.newSupplier }}</h3>
              <dl>
                <div>
                  <dt>Prix MWh</dt>
                  <dd>
                    <ul v-if="item.priceLines.length > 1" class="tariff-lines">
                      <li v-for="line in item.priceLines" :key="`new-${item.type}-${line}`">{{ line }}</li>
                    </ul>
                    <template v-else>{{ item.priceLabel }}</template>
                  </dd>
                </div>
                <div><dt>Abonnement</dt><dd>{{ formatCurrency(item.newSubscription) }}/an</dd></div>
                <div><dt>Coût annuel</dt><dd>{{ formatCurrency(item.newAnnual) }}</dd></div>
                <div><dt>Sur {{ item.horizon }} mois</dt><dd>{{ formatCurrency(item.newHorizon, 0) }}</dd></div>
              </dl>
            </div>
          </div>

          <div class="saving-banner">
            <div>
              <span>Économie réalisable</span>
              <strong>{{ formatNumber(item.savingPercent, 1) }}%</strong>
              <p>À profil constant, sur la base de la consommation annuelle renseignée.</p>
            </div>
            <div>
              <span>Sur {{ item.horizon }} mois</span>
              <strong>{{ formatCurrency(item.horizonSaving, 0) }}</strong>
              <p>Soit {{ formatCurrency(item.yearlySaving, 0) }} par an.</p>
            </div>
          </div>
        </section>

        <section v-if="results.length > 1" class="report-section total-report">
          <div>
            <h2>Économie totale électricité + gaz</h2>
            <p>Cumul des économies projetées sur les contrats étudiés.</p>
          </div>
          <div class="saving-banner">
            <div>
              <span>Économie cumulée</span>
              <strong>{{ formatNumber(totalPercent, 1) }}%</strong>
            </div>
            <div>
              <span>Sur la durée des contrats</span>
              <strong>{{ formatCurrency(totalSaving, 0) }}</strong>
            </div>
          </div>
        </section>

        <section class="report-section">
          <div>
            <h2>Dernière étape</h2>
            <p>Une transition simple vers la nouvelle offre retenue.</p>
          </div>
          <div class="timeline">
            <div>
              <span>1</span>
              <strong>Validation et signature</strong>
              <p>Finalisation des éléments contractuels avec le fournisseur retenu.</p>
            </div>
            <div>
              <span>2</span>
              <strong>Mise en place</strong>
              <p>Transition {{ earliestEndDate ? 'à partir du ' : '' }}{{ formatDate(earliestEndDate) }}.</p>
            </div>
            <div>
              <span>3</span>
              <strong>Suivi R&A Energy</strong>
              <p>Accompagnement pour sécuriser les échéances et les futures optimisations.</p>
            </div>
          </div>
        </section>

        <footer class="report-footer">
          <span>R&A Energy - Étude indicative</span>
          <span>Prix HT, hors taxes spécifiques et hors acheminement Enedis/GRDF.</span>
        </footer>
      </article>
    </section>
  </div>
</template>

<style scoped>
@reference "@/assets/css/main.css";

.study-page {
  min-width: 0;
  background: #f7fbf2;
  color: #111827;
  font-family: "Poppins", sans-serif;
}

.study-header {
  display: flex;
  align-items: center;
  justify-content: space-between;
  gap: 24px;
  padding: 14px 0;
  background: rgba(247, 251, 242, .9);
  border-bottom: 1px solid rgba(49, 105, 78, .12);
  backdrop-filter: blur(14px);
}

.brand {
  display: inline-flex;
  align-items: center;
  gap: 12px;
  color: inherit;
  text-decoration: none;
}

.brand-logo {
  width: 34px;
  height: 30px;
}

.brand strong,
.brand small {
  display: block;
}

.brand strong {
  font-family: "Manrope", sans-serif;
  font-size: 18px;
  font-weight: 600;
}

.brand small {
  color: rgba(17, 24, 39, .58);
  font-size: 12px;
}

.back-link {
  color: #31694e;
  font-weight: 600;
  text-decoration: none;
}

.workspace {
  width: min(1180px, 100%);
  margin: 0 auto;
  padding: 32px 0 48px;
}

.intro {
  max-width: 760px;
  margin-bottom: 30px;
}

.eyebrow {
  display: inline-flex;
  margin-bottom: 14px;
  padding: 6px 12px;
  border: 1px solid rgba(49, 105, 78, .18);
  border-radius: 999px;
  background: rgba(187, 200, 99, .22);
  color: #31694e;
  font-size: 13px;
  font-weight: 700;
}

.intro h1 {
  margin: 0;
  max-width: 720px;
  font-size: clamp(30px, 3.2vw, 44px);
  font-weight: 800;
  line-height: 1;
  letter-spacing: 0;
}

.intro p {
  max-width: 680px;
  margin: 18px 0 0;
  color: #4b5563;
  font-size: 17px;
  line-height: 1.7;
}

.supplier-notice {
  margin: 0 0 18px;
  border: 1px solid #d8e0d2;
  border-radius: 8px;
  padding: 12px 16px;
  background: #fff;
  color: #4b5563;
  font-size: 14px;
}

.supplier-notice a,
.supplier-retry {
  color: #31694e;
  text-decoration: underline;
}

button.supplier-retry {
  min-height: auto;
  border-radius: 0;
  padding: 0 4px;
  background: transparent;
  color: #31694e;
}

.study-form {
  display: grid;
  gap: 18px;
}

.panel,
.subpanel {
  border: 1px solid rgba(49, 105, 78, .14);
  border-radius: 8px;
  background: #ffffff;
  box-shadow: 0 12px 32px rgba(17, 24, 39, .05);
}

.panel {
  padding: clamp(20px, 3vw, 30px);
}

.subpanel {
  margin-top: 20px;
  padding: 20px;
  background: #fbfdf7;
}

.panel-heading {
  display: flex;
  align-items: center;
  gap: 12px;
  margin-bottom: 18px;
}

.panel-heading span {
  display: inline-grid;
  width: 34px;
  height: 34px;
  place-items: center;
  border-radius: 50%;
  background: #31694e;
  color: #fff;
  font-size: 13px;
  font-weight: 800;
}

.panel h2,
.subpanel h3 {
  margin: 0;
  font-family: "Manrope", sans-serif;
  font-weight: 800;
}

.grid {
  display: grid;
  gap: 14px;
}

.grid-2 {
  grid-template-columns: repeat(2, minmax(0, 1fr));
}

.grid-3 {
  grid-template-columns: repeat(3, minmax(0, 1fr));
}

.grid-4 {
  grid-template-columns: repeat(4, minmax(0, 1fr));
}

.wide {
  grid-column: span 2;
}

.field {
  position: relative;
  display: grid;
  gap: 7px;
}

.field span {
  color: #374151;
  font-size: 13px;
  font-weight: 700;
}

.field input,
.field select {
  width: 100%;
  min-height: 46px;
  border: 1px solid #d8e0d2;
  border-radius: 8px;
  padding: 0 13px;
  background: #fff;
  color: #111827;
  font: inherit;
}

.field select {
  appearance: none;
  padding-right: 42px;
  background-image:
    linear-gradient(45deg, transparent 50%, #111827 50%),
    linear-gradient(135deg, #111827 50%, transparent 50%);
  background-position:
    calc(100% - 22px) 50%,
    calc(100% - 14px) 50%;
  background-size: 8px 8px, 8px 8px;
  background-repeat: no-repeat;
  cursor: pointer;
}

.field input:focus,
.field select:focus {
  border-color: #31694e;
  outline: 3px solid rgba(49, 105, 78, .12);
}

.field input.error {
  border-color: #dc2626;
}

.field small {
  color: #6b7280;
  font-size: 11px;
  font-weight: 600;
}

.field input.error + small {
  color: #dc2626;
  font-size: 12px;
  font-weight: 700;
}

.tariff-panel p,
.tariff-panel-inner p {
  margin: 8px 0 16px;
  color: #6b7280;
  font-size: 13px;
}

.company-field {
  z-index: 3;
}

.company-suggestions {
  position: absolute;
  top: calc(100% + 8px);
  right: 0;
  left: 0;
  z-index: 20;
  max-height: 320px;
  overflow: auto;
  border: 1px solid #d8e0d2;
  border-radius: 8px;
  padding: 6px;
  background: #fff;
  box-shadow: 0 18px 36px rgba(17, 24, 39, .12);
}

.company-suggestions p {
  margin: 0;
  padding: 12px;
  color: #6b7280;
  font-size: 13px;
}

.company-option {
  display: grid;
  width: 100%;
  min-height: auto;
  gap: 3px;
  border-radius: 8px;
  padding: 10px 12px;
  background: transparent;
  color: #111827;
  text-align: left;
}

.company-option:hover,
.company-option:focus {
  background: #f7fbf2;
  outline: none;
}

.company-option strong {
  font-size: 14px;
}

.company-option span,
.company-option small {
  color: #6b7280;
  font-size: 12px;
  font-weight: 500;
}

.segmented {
  display: flex;
  flex-wrap: wrap;
  gap: 10px;
}

.segmented label {
  cursor: pointer;
}

.segmented input {
  position: absolute;
  opacity: 0;
}

.segmented span {
  display: inline-flex;
  min-height: 42px;
  align-items: center;
  border: 1px solid rgba(49, 105, 78, .18);
  border-radius: 999px;
  padding: 0 16px;
  background: #fff;
  color: #4b5563;
  font-weight: 700;
}

.segmented input:checked + span {
  background: #31694e;
  color: #fff;
}

.segmented.compact {
  margin: 14px 0;
}

.form-actions {
  display: flex;
  align-items: center;
  justify-content: space-between;
  gap: 20px;
  padding: 22px 0 0;
}

.form-actions p {
  margin: 0;
  color: #6b7280;
  font-size: 13px;
}

button {
  min-height: 48px;
  border: 0;
  border-radius: 999px;
  padding: 0 24px;
  background: linear-gradient(180deg, #bbc863, #31694e);
  color: #fff;
  cursor: pointer;
  font: inherit;
  font-weight: 800;
}

button.secondary {
  border: 1px solid rgba(49, 105, 78, .2);
  background: #fff;
  color: #31694e;
}

.report {
  padding: 28px 0 80px;
}

.report-actions {
  display: flex;
  justify-content: flex-end;
  gap: 12px;
  width: min(1040px, 100%);
  margin: 0 auto 18px;
}

.report-sheet {
  width: min(1040px, 100%);
  margin: 0 auto;
  border-radius: 8px;
  background: #fff;
  border: 1px solid rgba(49, 105, 78, .16);
  box-shadow: 0 12px 32px rgba(49, 105, 78, .08);
  overflow: hidden;
}

.cover {
  display: grid;
  grid-template-columns: 88px 1fr;
  gap: 24px;
  align-items: center;
  padding: 42px;
  background: linear-gradient(180deg, #ffffff 0%, #f7fbf2 100%);
  color: #111827;
  border-bottom: 4px solid #31694e;
}

.cover-logo {
  width: 82px;
  height: 72px;
  padding: 16px;
  border-radius: 8px;
  border: 1px solid rgba(49, 105, 78, .18);
  background: #fff;
}

.report-kicker {
  margin: 0 0 8px;
  color: #31694e;
  font-weight: 800;
  text-transform: uppercase;
  letter-spacing: .08em;
}

.cover h1 {
  margin: 0;
  max-width: 720px;
  font-size: clamp(34px, 5vw, 58px);
  font-weight: 800;
  line-height: 1;
}

.cover p:last-child {
  margin: 14px 0 0;
  color: #4b5563;
}

.report-section {
  padding: 34px 42px;
  border-bottom: 1px solid #edf1e8;
}

.report-section h2 {
  margin: 0;
  font-size: 28px;
  font-weight: 800;
}

.report-section p {
  margin: 8px 0 0;
  color: #6b7280;
}

.info-grid,
.comparison-grid,
.tech-strip,
.timeline {
  display: grid;
  gap: 14px;
  margin-top: 20px;
}

.info-grid {
  grid-template-columns: repeat(2, minmax(0, 1fr));
}

.info-card,
.tech-strip div,
.timeline div {
  border: 1px solid #edf1e8;
  border-radius: 8px;
  padding: 16px;
  background: #fbfdf7;
}

.info-card span,
.tech-strip span,
.comparison-card > span,
.saving-banner span {
  display: block;
  color: #6b7280;
  font-size: 12px;
  font-weight: 800;
  text-transform: uppercase;
  letter-spacing: .08em;
}

.info-card strong,
.tech-strip strong {
  display: block;
  margin-top: 6px;
  color: #111827;
}

.section-title > span {
  color: #31694e;
  font-weight: 800;
}

.tech-strip {
  grid-template-columns: repeat(4, minmax(0, 1fr));
}

.comparison-grid {
  grid-template-columns: repeat(2, minmax(0, 1fr));
}

.comparison-card {
  border: 1px solid #e3e8dd;
  border-radius: 8px;
  padding: 22px;
}

.comparison-card.best {
  border-color: rgba(49, 105, 78, .35);
  background: #f7fbf2;
}

.comparison-card h3 {
  margin: 8px 0 18px;
  font-size: 24px;
  font-weight: 800;
}

.comparison-card dl,
.comparison-card div {
  margin: 0;
}

.comparison-card dl div {
  display: flex;
  justify-content: space-between;
  gap: 16px;
  padding: 12px 0;
  border-top: 1px solid #edf1e8;
}

.comparison-card dt {
  color: #6b7280;
}

.comparison-card dd {
  margin: 0;
  text-align: right;
  font-weight: 800;
}

.tariff-lines {
  display: grid;
  gap: 5px;
  margin: 0;
  padding: 0;
  list-style: none;
  text-align: right;
  line-height: 1.25;
}

.tariff-lines li {
  white-space: nowrap;
}

.saving-banner {
  display: grid;
  grid-template-columns: 1fr 1fr;
  gap: 14px;
  margin-top: 18px;
  border-radius: 8px;
  padding: 22px;
  border: 1px solid rgba(49, 105, 78, .18);
  background: #f0f7e8;
  color: #111827;
}

.saving-banner span,
.saving-banner p {
  color: #4b5563;
}

.saving-banner strong {
  display: block;
  margin-top: 6px;
  color: #31694e;
  font-size: 36px;
  line-height: 1;
}

.timeline {
  grid-template-columns: repeat(3, minmax(0, 1fr));
}

.timeline span {
  display: inline-grid;
  width: 32px;
  height: 32px;
  place-items: center;
  border-radius: 50%;
  background: #31694e;
  color: #fff;
  font-weight: 800;
}

.timeline strong {
  display: block;
  margin-top: 12px;
}

.report-footer {
  display: flex;
  justify-content: space-between;
  gap: 20px;
  padding: 18px 42px;
  color: #6b7280;
  font-size: 12px;
}

@media (max-width: 820px) {
  .grid-2,
  .grid-3,
  .grid-4,
  .info-grid,
  .tech-strip,
  .comparison-grid,
  .saving-banner,
  .timeline {
    grid-template-columns: 1fr;
  }

  .wide {
    grid-column: auto;
  }

  .form-actions,
  .report-actions,
  .report-footer {
    align-items: stretch;
    flex-direction: column;
  }

  .cover {
    grid-template-columns: 1fr;
    padding: 28px;
  }

  .report-section {
    padding: 26px;
  }
}

@media print {
  /* La mise en page CRM reste active à l’écran, puis s’efface pour le PDF. */
  :global(body.study-generator-page) {
    margin: 0 !important;
    background: #fff !important;
  }

  :global(body.study-generator-page #__nuxt > div) {
    display: block !important;
    min-height: 0 !important;
  }

  :global(body.study-generator-page #__nuxt > div > aside),
  :global(body.study-generator-page #__nuxt > div > header),
  :global(body.study-generator-page #__nuxt > div > nav),
  :global(body.study-generator-page #__nuxt > div > .fixed) {
    display: none !important;
  }

  :global(body.study-generator-page main:has(> .study-page)) {
    width: 100% !important;
    margin: 0 !important;
    padding: 0 !important;
  }

  @page {
    size: A4;
    margin: 10mm;
  }

  *,
  *::before,
  *::after {
    print-color-adjust: exact !important;
    -webkit-print-color-adjust: exact !important;
  }

  .no-print {
    display: none !important;
  }

  .study-page,
  .report {
    padding: 0;
    background: #fff;
  }

  .report-sheet {
    width: 100%;
    border: 0;
    box-shadow: none;
    border-radius: 0;
    overflow: visible;
  }

  .cover {
    break-inside: avoid;
  }

  .report-section {
    break-inside: auto;
  }

  .cover {
    padding: 28px;
    background: #f7fbf2 !important;
    color: #111827 !important;
    border-bottom-color: #31694e !important;
  }

  .cover-logo {
    background: #fff !important;
  }

  .comparison-card.best,
  .info-card,
  .tech-strip div,
  .timeline div {
    background: #fbfdf7 !important;
  }

  .comparison-grid {
    display: block;
  }

  .timeline {
    display: block;
  }

  .comparison-card {
    break-inside: avoid;
    page-break-inside: avoid;
    margin-bottom: 14px;
  }

  .timeline div {
    break-inside: avoid;
    page-break-inside: avoid;
    margin-bottom: 14px;
  }

  .comparison-card dl div,
  .saving-banner,
  .info-card,
  .tech-strip div,
  .timeline div {
    break-inside: avoid;
    page-break-inside: avoid;
  }

  .report-footer {
    break-inside: avoid;
    page-break-inside: avoid;
  }

  .saving-banner {
    background: #f0f7e8 !important;
    color: #111827 !important;
  }

  .report-section {
    padding: 22px 0;
  }

  .report-footer {
    padding: 14px 0 0;
  }
}
</style>
