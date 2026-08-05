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
        previewBusy: false,
        activeCategory: 'hair',
        style: { hair: { model: 0, texture: 1 } },
        catalog: { hair: { models: 0, textures: {} } },
        payments: { cash: true, bank: true },
        money: { cash: 0, bank: 0 },
        price: 0
    };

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

    function setFeedback(message = '', type = '') {
        previewFeedback.textContent = message;
        previewFeedback.className = `preview-feedback${type ? ` ${type}` : ''}`;
    }

    function metadata() {
        return state.catalog.hair || { models: 0, textures: {} };
    }

    function selection() {
        if (!state.style.hair || typeof state.style.hair !== 'object') {
            state.style.hair = { model: 0, texture: 1 };
        }
        return state.style.hair;
    }

    function maxTextures(model) {
        if (Number(model) <= 0) return 1;
        return Math.max(1, Number(metadata().textures?.[String(model)]) || 1);
    }

    function setInteractionDisabled(disabled) {
        document.querySelectorAll('button').forEach((button) => {
            if (button.dataset.paymentMethod) {
                const method = button.dataset.paymentMethod;
                button.disabled = disabled || !state.payments[method];
            } else {
                button.disabled = disabled;
            }
        });
    }

    async function previewHair(next) {
        if (!state.open || state.purchasing || state.previewBusy) return false;

        state.previewBusy = true;
        setInteractionDisabled(true);
        setFeedback('Applying haircut...');

        try {
            const result = await nui('previewStyle', {
                category: 'hair',
                model: next.model,
                texture: next.texture
            });

            if (!result.success) {
                setFeedback(result.message || 'Unable to apply that haircut.', 'error');
                return false;
            }

            state.style.hair = clone(result.selection || next);
            setFeedback('Preview applied.', 'success');
            return true;
        } catch (_) {
            setFeedback('The game client did not accept that preview.', 'error');
            return false;
        } finally {
            state.previewBusy = false;
            renderCategoryRail();
            renderActiveCategory();
        }
    }

    function createArrowControl(field, label) {
        const row = document.createElement('div');
        row.className = 'control-row';

        const text = document.createElement('span');
        text.className = 'control-label';
        text.textContent = label;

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

        const current = selection();
        if (field === 'model') {
            value.textContent = Number(current.model) === 0
                ? 'None'
                : `${Number(current.model) || 0} / ${metadata().models || 0}`;
        } else {
            const maximum = maxTextures(current.model);
            value.textContent = Number(current.model) === 0
                ? 'Default'
                : `${Number(current.texture) || 1} / ${maximum}`;
        }

        async function change(direction) {
            if (state.previewBusy || state.purchasing) return;

            const active = selection();
            const candidate = clone(active);

            if (field === 'model') {
                candidate.model = wrap(
                    (Number(active.model) || 0) + direction,
                    0,
                    Number(metadata().models) || 0
                );
                candidate.texture = candidate.model === 0
                    ? 1
                    : Math.min(Number(active.texture) || 1, maxTextures(candidate.model));
            } else {
                if ((Number(active.model) || 0) === 0) return;
                candidate.texture = wrap(
                    (Number(active.texture) || 1) + direction,
                    1,
                    maxTextures(active.model)
                );
            }

            await previewHair(candidate);
        }

        previous.addEventListener('click', () => change(-1));
        next.addEventListener('click', () => change(1));

        picker.append(previous, value, next);
        row.append(text, picker);
        return row;
    }

    function createCheckoutView() {
        const view = document.createElement('div');
        view.className = 'checkout-view';

        const card = document.createElement('div');
        card.className = 'checkout-card';
        card.innerHTML = `<p>Haircut service</p><strong>${money(state.price)}</strong><p>Your selected haircut is saved to this character after payment.</p>`;

        const cashBalance = document.createElement('div');
        cashBalance.className = 'balance-row';
        cashBalance.innerHTML = `<span>Cash Balance</span><strong>${money(state.money.cash)}</strong>`;

        const bankBalance = document.createElement('div');
        bankBalance.className = 'balance-row';
        bankBalance.innerHTML = `<span>Bank Balance</span><strong>${money(state.money.bank)}</strong>`;

        const paymentGrid = document.createElement('div');
        paymentGrid.className = 'payment-grid';

        const payCash = document.createElement('button');
        payCash.type = 'button';
        payCash.className = 'payment-button';
        payCash.dataset.paymentMethod = 'cash';
        payCash.textContent = 'Pay with Cash';
        payCash.disabled = state.purchasing || !state.payments.cash;
        payCash.addEventListener('click', () => purchase('cash'));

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

        paymentGrid.append(payCash, payBank);
        view.append(card, cashBalance, bankBalance, paymentGrid, feedback);
        return view;
    }

    function renderCategoryRail() {
        categoryRail.replaceChildren();

        const categories = [
            { id: 'hair', label: 'Hair' },
            { id: 'checkout', label: 'Checkout' }
        ];

        for (const category of categories) {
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
            button.disabled = state.purchasing || state.previewBusy;
            button.addEventListener('click', () => {
                if (state.purchasing || state.previewBusy) return;
                state.activeCategory = category.id;
                renderCategoryRail();
                renderActiveCategory();
            });
            categoryRail.append(button);
        }
    }

    function renderActiveCategory() {
        controls.replaceChildren();
        controlsScroll.scrollTop = 0;

        if (state.activeCategory === 'checkout') {
            sectionTitle.textContent = 'Checkout';
            sectionDescription.textContent = 'Review the haircut and choose cash or bank.';
            sectionCount.textContent = 'Cash / Bank';
            controls.append(createCheckoutView());
            checkoutButton.textContent = 'Choose Payment Above';
            checkoutButton.disabled = true;
        } else {
            sectionTitle.textContent = 'Hair';
            sectionDescription.textContent = 'Choose a native RedM hairstyle and hair color.';
            sectionCount.textContent = `${metadata().models || 0} styles`;
            controls.append(createArrowControl('model', 'Hair Style'));
            controls.append(createArrowControl('texture', 'Hair Color'));
            checkoutButton.textContent = 'Review & Pay';
            checkoutButton.disabled = state.purchasing || state.previewBusy;
        }

        cancelButton.disabled = state.purchasing || state.previewBusy;
    }

    async function purchase(method) {
        if (!state.open || state.purchasing || state.previewBusy) return;

        state.purchasing = true;
        setInteractionDisabled(true);

        const feedback = document.getElementById('checkout-feedback');
        if (feedback) {
            feedback.textContent = `Processing ${method} payment...`;
            feedback.className = 'checkout-feedback';
        }

        try {
            const result = await nui('purchase', { method });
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
        state.previewBusy = false;
        state.activeCategory = 'hair';
        state.style = data.style && typeof data.style === 'object'
            ? clone(data.style)
            : { hair: { model: 0, texture: 1 } };
        state.catalog = data.catalog || { hair: { models: 0, textures: {} } };
        state.payments = data.payments || { cash: true, bank: true };
        state.money = data.money || { cash: 0, bank: 0 };
        state.price = Number(data.price) || 0;

        document.getElementById('shop-name').textContent = data.shop || 'Barber';
        document.getElementById('header-price').textContent = money(state.price);

        setFeedback('');
        renderCategoryRail();
        renderActiveCategory();

        app.classList.add('visible');
        app.setAttribute('aria-hidden', 'false');
        requestAnimationFrame(() => nui('focus').catch(() => {}));
    }

    function closeMenu() {
        state.open = false;
        state.purchasing = false;
        state.previewBusy = false;
        app.classList.remove('visible');
        app.setAttribute('aria-hidden', 'true');
    }

    cancelButton.addEventListener('click', () => {
        if (!state.purchasing && !state.previewBusy) {
            nui('close').catch(() => {});
        }
    });

    checkoutButton.addEventListener('click', () => {
        if (state.purchasing || state.previewBusy) return;
        state.activeCategory = 'checkout';
        renderCategoryRail();
        renderActiveCategory();
    });

    document.addEventListener('keydown', (event) => {
        if (!state.open || state.purchasing || state.previewBusy) return;
        if (event.key === 'Escape' || event.key === 'Backspace') {
            event.preventDefault();
            nui('close').catch(() => {});
        }
    });

    window.addEventListener('message', (event) => {
        const data = event.data || {};

        if (data.action === 'open') {
            openMenu(data);
            return;
        }

        if (data.action === 'close') {
            closeMenu();
            return;
        }

        if (data.action === 'purchaseResult') {
            if (data.success) {
                state.purchasing = true;
                const feedback = document.getElementById('checkout-feedback');
                if (feedback) {
                    feedback.textContent = 'Haircut saved. Leaving the chair...';
                    feedback.className = 'checkout-feedback success';
                }
            } else {
                state.purchasing = false;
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
