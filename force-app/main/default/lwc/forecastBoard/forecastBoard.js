import { LightningElement, wire } from 'lwc';
import { refreshApex } from '@salesforce/apex';
import { ShowToastEvent } from 'lightning/platformShowToastEvent';
import getForecastSummary from '@salesforce/apex/SalesForecastService.getForecastSummary';
import generateForecasts from '@salesforce/apex/SalesForecastService.generateForecasts';

export default class ForecastBoard extends LightningElement {
    summary;
    error;
    isLoading = true;
    isGenerating = false;

    @wire(getForecastSummary)
    wiredSummary(result) {
        this.wiredSummaryResult = result;
        this.isLoading = false;
        if (result.data) {
            this.summary = result.data;
            this.error = undefined;
        } else if (result.error) {
            this.summary = undefined;
            this.error = this.reduceError(result.error);
        }
    }

    get currencyCode() {
        return this.summary && this.summary.currencyIsoCode ? this.summary.currencyIsoCode : 'USD';
    }

    get nextMonthLabel() {
        return this.formatCurrency(this.summary ? this.summary.nextMonthForecast : 0);
    }

    get pipelineLabel() {
        return this.formatCurrency(this.summary ? this.summary.pipelineValue : 0);
    }

    get confidenceLabel() {
        return this.summary && this.summary.confidence != null
            ? `${Number(this.summary.confidence).toFixed(0)}%`
            : '—';
    }

    get modelVersion() {
        return this.summary && this.summary.modelVersion ? this.summary.modelVersion : 'apex-trend-v1';
    }

    get generatedAt() {
        return this.summary && this.summary.generatedAt ? this.summary.generatedAt : '';
    }

    get usingFallback() {
        return this.summary ? this.summary.usingFallback === true : false;
    }

    get points() {
        if (!this.summary || !this.summary.points) {
            return [];
        }
        return this.summary.points;
    }

    get chartBars() {
        const rows = this.points;
        let max = 0;
        for (const row of rows) {
            const candidates = [row.actual, row.predicted, row.upperBound];
            for (const candidate of candidates) {
                const value = candidate == null ? 0 : Number(candidate);
                if (value > max) {
                    max = value;
                }
            }
        }
        return rows.map((row, index) => {
            const isPrediction = row.predicted != null;
            const value = isPrediction ? Number(row.predicted) : Number(row.actual == null ? 0 : row.actual);
            const height = max === 0 ? 2 : Math.max(3, Math.round((value / max) * 150));
            return {
                ...row,
                key: `${row.period}-${index}`,
                isPrediction,
                barClass: isPrediction ? 'chart-bar chart-bar_predicted' : 'chart-bar chart-bar_actual',
                barHeight: `height: ${height}px`,
                valueLabel: this.formatCompact(value),
                tooltip: `${row.label}: ${this.formatCurrency(value)}`,
                markerClass: isPrediction ? 'legend-dot legend-dot_predicted' : 'legend-dot legend-dot_actual'
            };
        });
    }

    get tableRows() {
        return this.points.map((row, index) => ({
            ...row,
            key: `${row.period}-row-${index}`,
            actualText: row.actual == null ? '—' : this.formatCurrency(row.actual),
            predictedText: row.predicted == null ? '—' : this.formatCurrency(row.predicted),
            rangeText: row.predicted == null
                ? '—'
                : `${this.formatCurrency(row.lowerBound)} – ${this.formatCurrency(row.upperBound)}`,
            confidenceText: row.confidence == null ? '—' : `${Number(row.confidence).toFixed(0)}%`,
            opportunityText: row.opportunityCount == null ? '0' : String(row.opportunityCount),
            rowClass: row.predicted == null ? 'row-actual' : 'row-predicted',
            typeClass: row.predicted == null ? 'tag tag_actual' : 'tag tag_predicted'
        }));
    }

    get topReps() {
        if (!this.summary || !this.summary.topReps) {
            return [];
        }
        return this.summary.topReps.map((rep, index) => ({
            ...rep,
            key: rep.ownerId || `rep-${index}`,
            rank: index + 1,
            wonAmountText: this.formatCurrency(rep.wonAmount),
            initials: this.initials(rep.ownerName),
            medalClass: index === 0 ? 'rep-medal rep-medal_gold' : index === 1 ? 'rep-medal rep-medal_silver' : 'rep-medal'
        }));
    }

    get hasSummary() {
        return this.summary != null;
    }

    get hasTopReps() {
        return this.topReps.length > 0;
    }

    initials(name) {
        if (!name) {
            return '?';
        }
        return name
            .split(' ')
            .filter((part) => part.length > 0)
            .slice(0, 2)
            .map((part) => part.charAt(0).toUpperCase())
            .join('');
    }

    async handleRefresh() {
        this.isLoading = true;
        try {
            await refreshApex(this.wiredSummaryResult);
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

    async handleGenerate() {
        this.isGenerating = true;
        try {
            const count = await generateForecasts();
            this.dispatchEvent(new ShowToastEvent({
                title: 'Forecast stored',
                message: `${count} monthly forecast rows saved. Review them in the Sales Forecast tab.`,
                variant: 'success'
            }));
            await refreshApex(this.wiredSummaryResult);
        } catch (error) {
            this.dispatchEvent(new ShowToastEvent({
                title: 'Unable to generate forecast',
                message: this.reduceError(error),
                variant: 'error'
            }));
        } finally {
            this.isGenerating = false;
        }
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
            return `${this.currencyCode} ${Math.round(amount)}`;
        }
    }

    formatCompact(value) {
        const amount = value == null ? 0 : Number(value);
        if (Math.abs(amount) >= 1000000) {
            return `$${(amount / 1000000).toFixed(1)}M`;
        }
        if (Math.abs(amount) >= 1000) {
            return `$${(amount / 1000).toFixed(0)}K`;
        }
        return `$${Math.round(amount)}`;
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
