(() => {
    'use strict';

    const app = document.getElementById('barber-app');
    const categoryRail = document.getElementById('category-rail');
    const controls = document.getElementById('controls');
    const controlsScroll = document.getElementById('controls-scroll');
    const sectionTitle = document.getElementById('section-title');
    const sectionDescription = document.getElementById('section-description');
    const sectionCount = document.getElementById('section-count');
    const previewFeedback = document.getElementById('preview-feedback');
    const cancelButton = document.getElementById('cancel-button');
    const checkoutButton = document.getElementById('checkout-button');

    const state = {
        open: false,
        purchasing: false,
        gender: 'male',
        style: { hair: { model: 0, texture: 1 }, beard: { model: 0, texture: 1 } },
        originalStyle: {},
        features: {},
        originalFeatures: {},
        cosmetics: {},
        originalCosmetics: {},
        catalog: {},
        featureGroups: [],
        categories: [],
        activeCategory: 'hair',
        payments: { cash: true, bank: true },
        money: { cash: 0, bank: 0 },
        price: 0,
        styleBusy: new Set(),
        featureTimers: new Map(),
        cosmeticBusy: new Set()
    };


    const DEFAULT_FEATURE_GROUPS = [
        {
            id: 'face', label: 'Face', description: 'Overall face, forehead, head, and neck proportions.',
            features: [
                ['head_width', 'Head Width'], ['face_width', 'Face Width'], ['face_depth', 'Face Depth'],
                ['forehead_size', 'Forehead Size'], ['neck_width', 'Neck Width'], ['neck_depth', 'Neck Depth']
            ]
        },
        {
            id: 'brows', label: 'Eyebrows', description: 'Eyebrow height, width, and depth.',
            features: [
                ['eyebrow_height', 'Eyebrow Height'], ['eyebrow_width', 'Eyebrow Width'], ['eyebrow_depth', 'Eyebrow Depth']
            ]
        },
        {
            id: 'eyes', label: 'Eyes', description: 'Eyelid shape, eye depth, angle, spacing, and height.',
            features: [
                ['eyelid_height', 'Eyelid Height'], ['eyelid_width', 'Eyelid Width'], ['eyes_depth', 'Eye Depth'],
                ['eyes_angle', 'Eye Angle'], ['eyes_distance', 'Eye Spacing'], ['eyes_height', 'Eye Height']
            ]
        },
        {
            id: 'nose', label: 'Nose', description: 'Nose width, size, height, angle, curve, and nostril spacing.',
            features: [
                ['nose_width', 'Nose Width'], ['nose_size', 'Nose Size'], ['nose_height', 'Nose Height'],
                ['nose_angle', 'Nose Angle'], ['nose_curvature', 'Nose Curvature'], ['nostrils_distance', 'Nostril Spacing']
            ]
        },
        {
            id: 'mouth', label: 'Mouth', description: 'Mouth width, depth, and horizontal or vertical position.',
            features: [
                ['mouth_width', 'Mouth Width'], ['mouth_depth', 'Mouth Depth'],
                ['mouth_y_pos', 'Mouth Vertical Position'], ['mouth_x_pos', 'Mouth Horizontal Position']
            ]
        },
        {
            id: 'lips', label: 'Lips', description: 'Upper lip, lower lip, and mouth-corner shaping.',
            features: [
                ['upper_lip_height', 'Upper Lip Height'], ['upper_lip_width', 'Upper Lip Width'],
                ['upper_lip_depth', 'Upper Lip Depth'], ['lower_lip_height', 'Lower Lip Height'],
                ['lower_lip_width', 'Lower Lip Width'], ['mouth_corner_left_width', 'Left Corner Width'],
                ['mouth_corner_right_width', 'Right Corner Width'], ['mouth_corner_left_depth', 'Left Corner Depth'],
                ['mouth_corner_right_depth', 'Right Corner Depth'], ['mouth_corner_left_height', 'Left Corner Height'],
                ['mouth_corner_right_height', 'Right Corner Height'],
                ['mouth_corner_left_lips_distance', 'Left Corner Distance'],
                ['mouth_corner_right_lips_distance', 'Right Corner Distance']
            ]
        },
        {
            id: 'jaw', label: 'Jaw', description: 'Jaw height, width, and depth.',
            features: [['jaw_height', 'Jaw Height'], ['jaw_width', 'Jaw Width'], ['jaw_depth', 'Jaw Depth']]
        },
        {
            id: 'chin', label: 'Chin', description: 'Chin height, width, and depth.',
            features: [['chin_height', 'Chin Height'], ['chin_width', 'Chin Width'], ['chin_depth', 'Chin Depth']]
        },
        {
            id: 'cheeks', label: 'Cheeks', description: 'Cheekbone height, width, and depth.',
            features: [
                ['cheekbones_height', 'Cheekbone Height'], ['cheekbones_width', 'Cheekbone Width'],
                ['cheekbones_depth', 'Cheekbone Depth']
            ]
        },
        {
            id: 'ears', label: 'Ears', description: 'Ear width, angle, height, and size.',
            features: [
                ['ears_width', 'Ear Width'], ['ears_angle', 'Ear Angle'],
                ['ears_height', 'Ear Height'], ['ears_size', 'Ear Size']
            ]
        }
    ];

    function buildFeatureGroupsFromUi() {
        return DEFAULT_FEATURE_GROUPS.map((group) => ({
            id: group.id,
            label: group.label,
            description: group.description,
            features: group.features.map(([key, label]) => ({
                key,
                label,
                value: Number(state.features[key]) || 0,
                min: -100,
                max: 100,
                step: 1
            }))
        }));
    }

    const resourceName = typeof GetParentResourceName === 'function'
        ? GetParentResourceName()
        : 'node7-barbers';

    async function nui(name, payload = {}) {
        const response = await fetch(`https://${resourceName}/${name}`, {
            method: 'POST',
            headers: { 'Content-Type': 'application/json; charset=UTF-8' },
            body: JSON.stringify(payload)
        });
        return response.json();
    }

    function clone(value) {
        return JSON.parse(JSON.stringify(value));
    }

    function money(value) {
        return `$${Math.max(0, Number(value) || 0).toLocaleString('en-CA')}`;
    }

    function wrap(value, minimum, maximum) {
        if (maximum < minimum) return minimum;
        if (value > maximum) return minimum;
        if (value < minimum) return maximum;
        return value;
    }

    function clamp(value, minimum, maximum) {
        return Math.min(maximum, Math.max(minimum, Number(value) || 0));
    }

    function setFeedback(message = '', type = '') {
        previewFeedback.textContent = message;
        previewFeedback.className = `preview-feedback${type ? ` ${type}` : ''}`;
    }

    function metadata(category) {
        return state.catalog[category] || { models: 0, textures: {} };
    }

    function selection(category) {
        if (!state.style[category] || typeof state.style[category] !== 'object') {
            state.style[category] = { model: 0, texture: 1 };
        }
        return state.style[category];
    }

    function maxTextures(category, model) {
        if (Number(model) <= 0) return 1;
        return Math.max(1, Number(metadata(category).textures?.[String(model)]) || 1);
    }

    function setInteractionDisabled(disabled) {
        document.querySelectorAll('button, input').forEach((element) => {
            if (element === cancelButton) {
                element.disabled = disabled;
                return;
            }
            if (element.dataset.paymentMethod) {
                const method = element.dataset.paymentMethod;
                element.disabled = disabled || !state.payments[method];
                return;
            }
            element.disabled = disabled;
        });
    }

    async function previewStyle(category, nextSelection) {
        if (!state.open || state.purchasing || state.styleBusy.has(category)) return false;
        state.styleBusy.add(category);
        renderActiveCategory();
        setFeedback(`Applying ${category}...`);

        try {
            const result = await nui('previewStyle', {
                category,
                model: nextSelection.model,
                texture: nextSelection.texture
            });
            if (!result.success) {
                setFeedback(result.message || `The ${category} style could not be applied.`, 'error');
                return false;
            }
            state.style[category] = result.selection || nextSelection;
            setFeedback(`${category === 'hair' ? 'Hair' : 'Beard'} applied.`, 'success');
            return true;
        } catch (_) {
            setFeedback('The game client did not accept the style change.', 'error');
            return false;
        } finally {
            state.styleBusy.delete(category);
            renderActiveCategory();
        }
    }

    async function previewCosmetic(cosmetic, value) {
        if (!state.open || state.purchasing || state.cosmeticBusy.has(cosmetic)) return false;
        state.cosmeticBusy.add(cosmetic);
        setFeedback('Applying cosmetic option...');

        try {
            const result = await nui('previewCosmetic', { cosmetic, value });
            if (!result.success) {
                setFeedback(result.message || 'That cosmetic option could not be applied.', 'error');
                return false;
            }
            if (result.cosmetics && typeof result.cosmetics === 'object') {
                Object.assign(state.cosmetics, result.cosmetics);
            } else if (typeof result.value === 'number') {
                state.cosmetics[cosmetic] = result.value;
            }
            setFeedback('Cosmetic option applied.', 'success');
            return true;
        } catch (_) {
            setFeedback('The game client did not accept the cosmetic change.', 'error');
            return false;
        } finally {
            state.cosmeticBusy.delete(cosmetic);
        }
    }

    async function sendFeature(feature, value) {
        if (!state.open || state.purchasing) return;
        try {
            const result = await nui('previewFeature', { feature, value });
            if (!result.success) {
                setFeedback(result.message || 'That facial adjustment could not be applied.', 'error');
            } else if (typeof result.value === 'number') {
                state.features[feature] = result.value;
            }
        } catch (_) {
            setFeedback('The game client did not accept the facial adjustment.', 'error');
        }
    }

    function queueFeature(feature, value, immediate = false) {
        const current = state.featureTimers.get(feature);
        if (current) clearTimeout(current);
        state.features[feature] = value;

        if (immediate) {
            state.featureTimers.delete(feature);
            sendFeature(feature, value);
            return;
        }

        const timer = setTimeout(() => {
            state.featureTimers.delete(feature);
            sendFeature(feature, state.features[feature]);
        }, 65);
        state.featureTimers.set(feature, timer);
    }

    function createArrowControl(category, property, label) {
        const row = document.createElement('div');
        row.className = 'control-row';

        const labelElement = document.createElement('span');
        labelElement.className = 'control-label';
        labelElement.textContent = label;

        const picker = document.createElement('div');
        picker.className = 'arrow-picker';

        const previous = document.createElement('button');
        previous.type = 'button';
        previous.className = 'step-button';
        previous.textContent = '‹';
        previous.setAttribute('aria-label', `Previous ${label}`);

        const value = document.createElement('strong');
        value.className = 'control-value';

        const next = document.createElement('button');
        next.type = 'button';
        next.className = 'step-button';
        next.textContent = '›';
        next.setAttribute('aria-label', `Next ${label}`);

        const renderValue = () => {
            const selected = selection(category);
            if (property === 'model') {
                value.textContent = selected.model === 0
                    ? 'None'
                    : `${selected.model} / ${metadata(category).models}`;
            } else {
                value.textContent = selected.model === 0
                    ? 'No Color'
                    : `${selected.texture} / ${maxTextures(category, selected.model)}`;
            }
            const busy = state.styleBusy.has(category) || state.purchasing;
            previous.disabled = busy || (property === 'texture' && selected.model === 0);
            next.disabled = busy || (property === 'texture' && selected.model === 0);
        };

        async function change(direction) {
            if (state.styleBusy.has(category) || state.purchasing) return;
            const current = clone(selection(category));
            const nextSelection = clone(current);

            if (property === 'model') {
                nextSelection.model = wrap(
                    Number(current.model) + direction,
                    0,
                    Number(metadata(category).models) || 0
                );
                nextSelection.texture = 1;
            } else {
                if (Number(current.model) === 0) return;
                nextSelection.texture = wrap(
                    Number(current.texture) + direction,
                    1,
                    maxTextures(category, current.model)
                );
            }

            const success = await previewStyle(category, nextSelection);
            if (!success) state.style[category] = current;
            renderValue();
        }

        previous.addEventListener('click', () => change(-1));
        next.addEventListener('click', () => change(1));

        picker.append(previous, value, next);
        row.append(labelElement, picker);
        renderValue();
        return row;
    }

    function createCosmeticArrow(cosmetic, label, minimum, maximum, formatter) {
        const row = document.createElement('div');
        row.className = 'control-row';

        const labelElement = document.createElement('span');
        labelElement.className = 'control-label';
        labelElement.textContent = label;

        const picker = document.createElement('div');
        picker.className = 'arrow-picker';

        const previous = document.createElement('button');
        previous.type = 'button';
        previous.className = 'step-button';
        previous.textContent = '‹';

        const value = document.createElement('strong');
        value.className = 'control-value';

        const next = document.createElement('button');
        next.type = 'button';
        next.className = 'step-button';
        next.textContent = '›';

        const renderValue = () => {
            const current = Number(state.cosmetics[cosmetic] ?? minimum);
            value.textContent = formatter ? formatter(current) : `${current} / ${maximum}`;
            const busy = state.cosmeticBusy.has(cosmetic) || state.purchasing;
            previous.disabled = busy;
            next.disabled = busy;
        };

        async function change(direction) {
            if (state.cosmeticBusy.has(cosmetic) || state.purchasing) return;
            const previousValue = Number(state.cosmetics[cosmetic] ?? minimum);
            const nextValue = wrap(previousValue + direction, minimum, maximum);
            state.cosmetics[cosmetic] = nextValue;
            renderValue();
            const success = await previewCosmetic(cosmetic, nextValue);
            if (!success) state.cosmetics[cosmetic] = previousValue;
            renderValue();
        }

        previous.addEventListener('click', () => change(-1));
        next.addEventListener('click', () => change(1));
        picker.append(previous, value, next);
        row.append(labelElement, picker);
        renderValue();
        return row;
    }

    function createCosmeticRange(cosmetic, label, minimum, maximum, step = 1) {
        const row = document.createElement('div');
        row.className = 'control-row';

        const labelElement = document.createElement('label');
        labelElement.className = 'control-label';
        labelElement.htmlFor = `cosmetic-${cosmetic}`;
        labelElement.textContent = label;

        const picker = document.createElement('div');
        picker.className = 'range-picker';

        const minus = document.createElement('button');
        minus.type = 'button';
        minus.className = 'step-button range-button';
        minus.textContent = '−';

        const range = document.createElement('input');
        range.type = 'range';
        range.id = `cosmetic-${cosmetic}`;
        range.min = String(minimum);
        range.max = String(maximum);
        range.step = String(step);
        range.value = String(state.cosmetics[cosmetic] ?? minimum);

        const value = document.createElement('strong');
        value.className = 'range-value';
        value.textContent = range.value;

        const plus = document.createElement('button');
        plus.type = 'button';
        plus.className = 'step-button range-button';
        plus.textContent = '+';

        let timer = null;
        const apply = (nextValue, immediate) => {
            const normalized = clamp(nextValue, minimum, maximum);
            state.cosmetics[cosmetic] = normalized;
            range.value = String(normalized);
            value.textContent = String(normalized);
            if (timer) clearTimeout(timer);
            if (immediate) {
                previewCosmetic(cosmetic, normalized);
            } else {
                timer = setTimeout(() => previewCosmetic(cosmetic, state.cosmetics[cosmetic]), 80);
            }
        };

        minus.addEventListener('click', () => apply(Number(range.value) - step, true));
        plus.addEventListener('click', () => apply(Number(range.value) + step, true));
        range.addEventListener('input', () => apply(Number(range.value), false));
        range.addEventListener('change', () => apply(Number(range.value), true));

        picker.append(minus, range, value, plus);
        row.append(labelElement, picker);
        return row;
    }

    function createFeatureControl(feature) {
        const row = document.createElement('div');
        row.className = 'control-row';

        const labelElement = document.createElement('label');
        labelElement.className = 'control-label';
        labelElement.htmlFor = `feature-${feature.key}`;
        labelElement.textContent = feature.label;

        const picker = document.createElement('div');
        picker.className = 'range-picker';

        const minus = document.createElement('button');
        minus.type = 'button';
        minus.className = 'step-button range-button';
        minus.textContent = '−';
        minus.setAttribute('aria-label', `Decrease ${feature.label}`);

        const range = document.createElement('input');
        range.type = 'range';
        range.id = `feature-${feature.key}`;
        range.min = String(feature.min ?? -100);
        range.max = String(feature.max ?? 100);
        range.step = String(feature.step ?? 1);
        range.value = String(state.features[feature.key] ?? feature.value ?? 0);

        const value = document.createElement('strong');
        value.className = 'range-value';
        value.textContent = range.value;

        const plus = document.createElement('button');
        plus.type = 'button';
        plus.className = 'step-button range-button';
        plus.textContent = '+';
        plus.setAttribute('aria-label', `Increase ${feature.label}`);

        const update = (nextValue, immediate) => {
            const normalized = clamp(nextValue, Number(range.min), Number(range.max));
            range.value = String(normalized);
            value.textContent = String(normalized);
            queueFeature(feature.key, normalized, immediate);
        };

        minus.addEventListener('click', () => update(Number(range.value) - Number(range.step), true));
        plus.addEventListener('click', () => update(Number(range.value) + Number(range.step), true));
        range.addEventListener('input', () => update(Number(range.value), false));
        range.addEventListener('change', () => update(Number(range.value), true));

        picker.append(minus, range, value, plus);
        row.append(labelElement, picker);
        return row;
    }

    function createCheckoutView() {
        const view = document.createElement('div');
        view.className = 'checkout-view';

        const card = document.createElement('div');
        card.className = 'checkout-card';
        card.innerHTML = `
            <p>Barber Service Total</p>
            <strong>${money(state.price)}</strong>
            <p>Saves hair, beard, and every facial adjustment to this character.</p>
        `;

        const cashBalance = document.createElement('div');
        cashBalance.className = 'balance-row';
        cashBalance.innerHTML = `<span>Cash Balance</span><strong>${money(state.money.cash)}</strong>`;

        const payCash = document.createElement('button');
        payCash.type = 'button';
        payCash.className = 'payment-button';
        payCash.dataset.paymentMethod = 'cash';
        payCash.textContent = 'Pay with Cash';
        payCash.disabled = state.purchasing || !state.payments.cash;
        payCash.addEventListener('click', () => purchase('cash'));

        const bankBalance = document.createElement('div');
        bankBalance.className = 'balance-row';
        bankBalance.innerHTML = `<span>Bank Balance</span><strong>${money(state.money.bank)}</strong>`;

        const payBank = document.createElement('button');
        payBank.type = 'button';
        payBank.className = 'payment-button';
        payBank.dataset.paymentMethod = 'bank';
        payBank.textContent = 'Pay with Bank';
        payBank.disabled = state.purchasing || !state.payments.bank;
        payBank.addEventListener('click', () => purchase('bank'));

        const feedback = document.createElement('p');
        feedback.id = 'checkout-feedback';
        feedback.className = 'checkout-feedback';
        feedback.setAttribute('aria-live', 'polite');

        view.append(card, cashBalance, payCash, bankBalance, payBank, feedback);
        return view;
    }

    function buildCategories() {
        const categories = [
            { id: 'hair', label: 'Hair', description: 'Native RedM hairstyles and hair colors.', type: 'style' }
        ];

        if (state.gender === 'male') {
            categories.push({ id: 'beard', label: 'Beard', description: 'Native RedM beard styles and beard colors.', type: 'style' });
        }

        for (const group of state.featureGroups) {
            categories.push({ ...group, type: 'features' });
        }

        categories.push({ id: 'checkout', label: 'Checkout', description: 'Review the service and choose cash or bank.', type: 'checkout' });
        state.categories = categories;
    }

    function renderCategoryRail() {
        categoryRail.replaceChildren();
        for (const category of state.categories) {
            const button = document.createElement('button');
            button.type = 'button';
            button.className = `category-button${state.activeCategory === category.id ? ' active' : ''}`;
            button.dataset.category = category.id;

            const label = document.createElement('span');
            label.textContent = category.label;
            const mark = document.createElement('span');
            mark.className = 'category-mark';
            mark.textContent = state.activeCategory === category.id ? '✓' : '›';

            button.append(label, mark);
            button.addEventListener('click', () => {
                if (state.purchasing) return;
                state.activeCategory = category.id;
                renderCategoryRail();
                renderActiveCategory();
            });
            categoryRail.append(button);
        }
    }

    function renderActiveCategory() {
        const category = state.categories.find((entry) => entry.id === state.activeCategory) || state.categories[0];
        if (!category) return;

        sectionTitle.textContent = category.label;
        sectionDescription.textContent = category.description || '';
        controls.replaceChildren();
        controlsScroll.scrollTop = 0;
        setFeedback('');

        if (category.type === 'style') {
            controls.append(createArrowControl(category.id, 'model', `${category.label} Style`));
            controls.append(createArrowControl(category.id, 'texture', `${category.label} Color`));
            sectionCount.textContent = `${metadata(category.id).models || 0} styles`;
        } else if (category.type === 'features') {
            let extraControls = 0;
            if (category.id === 'brows') {
                controls.append(createCosmeticArrow('eyebrows_t', 'Eyebrow Type', 1, Number(state.cosmetics.eyebrows_t_max) || 24));
                controls.append(createCosmeticArrow('eyebrows_id', 'Eyebrow Palette', 1, Number(state.cosmetics.eyebrows_id_max) || 25));
                controls.append(createCosmeticArrow('eyebrows_c1', 'Eyebrow Color', 0, Number(state.cosmetics.eyebrows_c1_max) || 64));
                controls.append(createCosmeticRange('eyebrows_op', 'Eyebrow Opacity', 0, 100, 5));
                extraControls = 4;
            }
            if (category.id === 'eyes') {
                controls.append(createCosmeticArrow('eyes_color', 'Eye Color', 1, Number(state.cosmetics.eyes_color_max) || 14));
                extraControls = 1;
            }
            for (const feature of category.features || []) {
                controls.append(createFeatureControl(feature));
            }
            sectionCount.textContent = `${(category.features || []).length + extraControls} controls`;
        } else {
            controls.append(createCheckoutView());
            sectionCount.textContent = 'Cash / Bank';
        }

        checkoutButton.textContent = category.id === 'checkout' ? 'Choose Payment Above' : 'Review & Pay';
        checkoutButton.disabled = state.purchasing || category.id === 'checkout';
        cancelButton.disabled = state.purchasing;
    }

    async function purchase(method) {
        if (!state.open || state.purchasing) return;
        state.purchasing = true;
        setInteractionDisabled(true);
        const feedback = document.getElementById('checkout-feedback');
        if (feedback) {
            feedback.textContent = `Processing ${method} payment...`;
            feedback.className = 'checkout-feedback';
        }

        try {
            const result = await nui('purchase', {
                method,
                features: state.features,
                cosmetics: state.cosmetics
            });
            if (!result.success) {
                state.purchasing = false;
                renderCategoryRail();
                renderActiveCategory();
                const currentFeedback = document.getElementById('checkout-feedback');
                if (currentFeedback) {
                    currentFeedback.textContent = result.message || 'Payment request was rejected.';
                    currentFeedback.className = 'checkout-feedback error';
                }
            }
        } catch (_) {
            state.purchasing = false;
            renderCategoryRail();
            renderActiveCategory();
            const currentFeedback = document.getElementById('checkout-feedback');
            if (currentFeedback) {
                currentFeedback.textContent = 'The game client did not accept the payment request.';
                currentFeedback.className = 'checkout-feedback error';
            }
        }
    }

    function openMenu(data) {
        state.open = true;
        state.purchasing = false;
        state.gender = data.gender === 'female' ? 'female' : 'male';
        state.style = data.style && typeof data.style === 'object'
            ? clone(data.style)
            : { hair: { model: 0, texture: 1 }, beard: { model: 0, texture: 1 } };
        state.originalStyle = clone(state.style);
        state.features = data.features && typeof data.features === 'object' ? clone(data.features) : {};
        state.originalFeatures = clone(state.features);
        state.cosmetics = data.cosmetics && typeof data.cosmetics === 'object' ? clone(data.cosmetics) : {};
        state.originalCosmetics = clone(state.cosmetics);
        state.catalog = data.catalog || {};
        state.featureGroups = buildFeatureGroupsFromUi();
        state.payments = data.payments || { cash: true, bank: true };
        state.money = data.money || { cash: 0, bank: 0 };
        state.price = Number(data.price) || 0;
        state.styleBusy.clear();
        state.cosmeticBusy.clear();
        state.featureTimers.forEach((timer) => clearTimeout(timer));
        state.featureTimers.clear();
        state.activeCategory = 'hair';

        document.getElementById('shop-name').textContent = data.shop || 'Barber';
        document.getElementById('header-price').textContent = money(state.price);

        buildCategories();
        renderCategoryRail();
        renderActiveCategory();

        app.classList.add('visible');
        app.setAttribute('aria-hidden', 'false');
        requestAnimationFrame(() => nui('focus').catch(() => {}));
    }

    function closeMenu() {
        state.open = false;
        state.purchasing = false;
        state.styleBusy.clear();
        state.cosmeticBusy.clear();
        state.featureTimers.forEach((timer) => clearTimeout(timer));
        state.featureTimers.clear();
        app.classList.remove('visible');
        app.setAttribute('aria-hidden', 'true');
    }

    cancelButton.addEventListener('click', () => {
        if (!state.purchasing) nui('close').catch(() => {});
    });

    checkoutButton.addEventListener('click', () => {
        if (state.purchasing) return;
        state.activeCategory = 'checkout';
        renderCategoryRail();
        renderActiveCategory();
    });

    document.addEventListener('keydown', (event) => {
        if (!state.open || state.purchasing) return;
        if (event.key === 'Escape' || event.key === 'Backspace') {
            event.preventDefault();
            nui('close').catch(() => {});
        }
    });

    window.addEventListener('message', (event) => {
        const data = event.data || {};
        if (data.action === 'open') openMenu(data);
        if (data.action === 'close') closeMenu();
        if (data.action === 'purchaseResult') {
            if (data.success) {
                state.purchasing = true;
                const feedback = document.getElementById('checkout-feedback');
                if (feedback) {
                    feedback.textContent = 'Barber changes saved. Leaving the chair...';
                    feedback.className = 'checkout-feedback success';
                }
            } else {
                state.purchasing = false;
                renderCategoryRail();
                renderActiveCategory();
                state.activeCategory = 'checkout';
                renderCategoryRail();
                renderActiveCategory();
                const feedback = document.getElementById('checkout-feedback');
                if (feedback) {
                    feedback.textContent = data.message || 'Payment failed.';
                    feedback.className = 'checkout-feedback error';
                }
            }
        }
    });
})();
