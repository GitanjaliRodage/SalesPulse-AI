import { LightningElement, api, wire } from 'lwc';
import { ShowToastEvent } from 'lightning/platformShowToastEvent';
import getLeadDetail from '@salesforce/apex/LeadConsoleController.getLeadDetail';
import rescoreLead from '@salesforce/apex/LeadConsoleController.rescoreLead';

export default class LeadScoreCard extends LightningElement {
    @api recordId;

    detail;
    error;
    isScoring = false;

    @wire(getLeadDetail, { leadId: '$recordId' })
    wiredDetail(result) {
        this.wiredDetailResult = result;
        if (result.data) {
            this.detail = result.data;
            this.error = undefined;
        } else if (result.error) {
            this.detail = undefined;
            this.error = this.reduceError(result.error);
        }
    }

    get lead() {
        return this.detail ? this.detail.leadRecord : undefined;
    }

    get score() {
        return this.detail ? this.detail.currentScore : undefined;
    }

    get hasLead() {
        return this.lead != null;
    }

    get hasScore() {
        return this.score != null;
    }

    get probability() {
        return this.score && this.score.Probability__c != null ? Number(this.score.Probability__c) : 0;
    }

    get probabilityLabel() {
        return this.hasScore ? `${this.probability.toFixed(1)}%` : 'Not scored';
    }

    get confidenceLabel() {
        return this.hasScore && this.score.Confidence__c != null
            ? `${Number(this.score.Confidence__c).toFixed(0)}% confidence`
            : 'Confidence unavailable';
    }

    get classification() {
        if (this.lead && this.lead.AI_Classification__c) {
            return this.lead.AI_Classification__c;
        }
        return 'Unscored';
    }

    get classificationClass() {
        const value = this.classification;
        if (value === 'Hot') {
            return 'score-pill score-pill_hot';
        }
        if (value === 'Warm') {
            return 'score-pill score-pill_warm';
        }
        if (value === 'Cold') {
            return 'score-pill score-pill_cold';
        }
        return 'score-pill score-pill_neutral';
    }

    get barVariant() {
        if (this.classification === 'Hot') {
            return 'success';
        }
        if (this.classification === 'Warm') {
            return 'warning';
        }
        if (this.classification === 'Cold') {
            return 'error';
        }
        return 'base';
    }

    get scoreSource() {
        if (this.score && this.score.Score_Source__c) {
            return this.score.Score_Source__c;
        }
        return this.lead && this.lead.AI_Score_Source__c ? this.lead.AI_Score_Source__c : 'Not scored yet';
    }

    get sourceClass() {
        return this.scoreSource === 'ML Service'
            ? 'source-pill source-pill_ml'
            : 'source-pill source-pill_fallback';
    }

    get modelVersion() {
        if (this.score && this.score.Model_Version__c) {
            return this.score.Model_Version__c;
        }
        return this.lead && this.lead.AI_Model_Version__c ? this.lead.AI_Model_Version__c : '—';
    }

    get lastScored() {
        const value = this.score ? this.score.Scored_At__c : this.lead ? this.lead.AI_Last_Scored__c : null;
        return value ? new Date(value).toLocaleString() : 'Never';
    }

    get reason() {
        if (this.score && this.score.Reason__c) {
            return this.score.Reason__c;
        }
        if (this.lead && this.lead.AI_Score_Reason__c) {
            return this.lead.AI_Score_Reason__c;
        }
        return 'Run AI scoring to generate an explainable conversion prediction.';
    }

    get factors() {
        const raw = this.score && this.score.Top_Factors__c ? this.score.Top_Factors__c : '';
        if (!raw) {
            return [];
        }
        return raw.split(';').map((value, index) => ({
            key: `factor-${index}`,
            label: value.trim()
        })).filter((item) => item.label.length > 0);
    }

    get hasFactors() {
        return this.factors.length > 0;
    }

    get history() {
        if (!this.detail || !this.detail.scoreHistory) {
            return [];
        }
        return this.detail.scoreHistory.slice(0, 5).map((row) => ({
            ...row,
            probabilityText: row.Probability__c == null ? '—' : `${Number(row.Probability__c).toFixed(1)}%`,
            scoredAtText: row.Scored_At__c ? new Date(row.Scored_At__c).toLocaleString() : '—'
        }));
    }

    get hasHistory() {
        return this.history.length > 0;
    }

    get isFallback() {
        return this.scoreSource === 'Heuristic Fallback';
    }

    get scoreButtonLabel() {
        return this.hasScore ? 'Re-score with AI' : 'Score with AI';
    }

    async handleRescore() {
        if (!this.recordId || this.isScoring) {
            return;
        }
        this.isScoring = true;
        try {
            const result = await rescoreLead({ leadId: this.recordId });
            this.dispatchEvent(new CustomEvent('scored', { detail: result }));
            this.dispatchEvent(new ShowToastEvent({
                title: 'AI score updated',
                message: `${result.classification} lead · ${Number(result.probability).toFixed(1)}% conversion probability (${result.source}).`,
                variant: result.source === 'ML Service' ? 'success' : 'warning'
            }));
            await this.refresh();
        } catch (error) {
            this.dispatchEvent(new ShowToastEvent({
                title: 'Unable to score lead',
                message: this.reduceError(error),
                variant: 'error'
            }));
        } finally {
            this.isScoring = false;
        }
    }

    async refresh() {
        try {
            this.detail = await getLeadDetail({ leadId: this.recordId });
            this.error = undefined;
        } catch (error) {
            this.error = this.reduceError(error);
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
        if (error.body && error.body.pageErrors && error.body.pageErrors.length) {
            return error.body.pageErrors.map((row) => row.message).join(', ');
        }
        return error.message || 'Unknown error';
    }
}
