import { LightningElement, wire } from 'lwc';
import { refreshApex } from '@salesforce/apex';
import { ShowToastEvent } from 'lightning/platformShowToastEvent';
import getDashboardData from '@salesforce/apex/AnalyticsController.getDashboardData';
import generateForecasts from '@salesforce/apex/SalesForecastService.generateForecasts';

export default class SalesDashboard extends LightningElement {
    dashboard;
    error;
    isLoading = true;
    isGenerating = false;

    @wire(getDashboardData)
    wiredDashboard(result) {
        this.wiredDashboardResult = result;
        this.isLoading = false;
        if (result.data) {
            this.dashboard = result.data;
            this.error = undefined;
        } else if (result.error) {
            this.dashboard = undefined;
            this.error = this.reduceError(result.error);
        }
    }

    get currencyCode() {
        return this.dashboard && this.dashboard.currencyIsoCode ? this.dashboard.currencyIsoCode : 'USD';
    }

    get metrics() {
        if (!this.dashboard) {
            return [];
        }
        const m = this.dashboard.metrics;
        return [
            {
                key: 'leads',
                label: 'Total leads',
                value: this.formatInteger(m.totalLeads),
                detail: `${this.formatInteger(m.unscoredLeads)} unscored`,
                icon: 'utility:lead',
                tone: 'metric_blue'
            },
            {
                key: 'conversion',
                label: 'Lead conversion rate',
                value: `${this.formatDecimal(m.conversionRate, 1)}%`,
                detail: `${this.formatInteger(m.convertedLeads)} converted`,
                icon: 'utility:trending',
                tone: 'metric_green'
            },
            {
                key: 'hot',
                label: 'Hot leads',
                value: this.formatInteger(m.hotLeads),
                detail: `${this.formatInteger(m.warmLeads)} warm · ${this.formatInteger(m.coldLeads)} cold`,
                icon: 'utility:priority',
                tone: 'metric_red'
            },
            {
                key: 'pipeline',
                label: 'Open pipeline',
                value: this.formatCurrency(m.pipelineValue),
                detail: `${this.formatInteger(m.openOpportunities)} open opportunities`,
                icon: 'utility:opportunity',
                tone: 'metric_blue'
            },
            {
                key: 'won',
                label: 'Closed won',
                value: this.formatCurrency(m.wonRevenue),
                detail: `${this.formatInteger(m.wonOpportunities)} wins · ${this.formatInteger(m.lostOpportunities)} losses`,
                icon: 'utility:check',
                tone: 'metric_green'
            },
            {
                key: 'expected',
                label: 'Expected revenue',
                value: this.formatCurrency(m.expectedRevenue),
                detail: 'Weighted open pipeline',
                icon: 'utility:forecast',
                tone: 'metric_blue'
            },
            {
                key: 'deal',
                label: 'Average deal size',
                value: this.formatCurrency(m.averageDealSize),
                detail: 'Across closed-won deals',
                icon: 'utility:money',
                tone: 'metric_green'
            },
            {
                key: 'score',
                label: 'Average lead score',
                value: `${this.formatDecimal(m.averageLeadScore, 1)}`,
                detail: 'AI conversion probability',
                icon: 'utility:lightbulb',
                tone: 'metric_purple'
            }
        ];
    }

    get sourceBars() {
        return this.decorateBuckets(this.dashboard ? this.dashboard.leadSources : []);
    }

    get funnelBars() {
        return this.decorateBuckets(this.dashboard ? this.dashboard.funnel : []);
    }

    get classificationBars() {
        return this.decorateBuckets(this.dashboard ? this.dashboard.classifications : []);
    }

    get generatedAt() {
        return this.dashboard && this.dashboard.metrics ? this.dashboard.metrics.generatedAt : '';
    }

    get hasDashboard() {
        return this.dashboard != null;
    }

    decorateBuckets(buckets) {
        const rows = buckets || [];
        let max = 0;
        for (const row of rows) {
            const value = row.value == null ? 0 : Number(row.value);
            if (value > max) {
                max = value;
            }
        }
        return rows.map((row, index) => {
            const value = row.value == null ? 0 : Number(row.value);
            return {
                ...row,
                key: `${row.label}-${index}`,
                valueText: this.formatInteger(value),
                width: max === 0 ? 'width: 0%' : `width: ${Math.max(2, Math.round((value / max) * 100))}%`,
                barClass: `bar-fill ${this.toneClass(row.tone)}`
            };
        });
    }

    toneClass(tone) {
        if (tone === 'hot') {
            return 'bar-fill_hot';
        }
        if (tone === 'warm') {
            return 'bar-fill_warm';
        }
        if (tone === 'cold') {
            return 'bar-fill_cold';
        }
        return 'bar-fill_default';
    }

    async handleRefresh() {
        this.isLoading = true;
        try {
            await refreshApex(this.wiredDashboardResult);
        } catch (error) {
            this.dispatchEvent(new ShowToastEvent({
                title: 'Refresh failed',
                message: this.reduceError(error),
                variant: 'error'
            }));
        } finally {
            this.isLoading = false;
        }
    }

    async handleGenerateForecasts() {
        this.isGenerating = true;
        try {
            const count = await generateForecasts();
            this.dispatchEvent(new ShowToastEvent({
                title: 'Forecast generated',
                message: `${count} monthly forecast rows were written to Sales Forecast.`,
                variant: 'success'
            }));
            await refreshApex(this.wiredDashboardResult);
        } catch (error) {
            this.dispatchEvent(new ShowToastEvent({
                title: 'Unable to generate forecasts',
                message: this.reduceError(error),
                variant: 'error'
            }));
        } finally {
            this.isGenerating = false;
        }
    }

    formatInteger(value) {
        return new Intl.NumberFormat('en-US', { maximumFractionDigits: 0 }).format(value == null ? 0 : value);
    }

    formatDecimal(value, digits) {
        return new Intl.NumberFormat('en-US', {
            minimumFractionDigits: digits,
            maximumFractionDigits: digits
        }).format(value == null ? 0 : value);
    }

    formatCurrency(value) {
        const amount = value == null ? 0 : Number(value);
        try {
            return new Intl.NumberFormat('en-US', {
                style: 'currency',
                currency: this.currencyCode,
                maximumFractionDigits: 0
            }).format(amount);
        } catch (error) {
            return `${this.currencyCode} ${this.formatInteger(amount)}`;
        }
    }

    reduceError(error) {
        if (error == null) {
            return 'Unknown error';
        }
        if (Array.isArray(error.body)) {
            return error.body.map((row) => row.message).join(', ');
        }
        if (error.body && error.body.message) {
            return error.body.message;
        }
        return error.message || 'Unknown error';
    }
}
