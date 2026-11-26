import { LightningElement, wire } from 'lwc';
import { NavigationMixin } from 'lightning/navigation';
import { refreshApex } from '@salesforce/apex';
import { ShowToastEvent } from 'lightning/platformShowToastEvent';
import getLeads from '@salesforce/apex/LeadConsoleController.getLeads';
import getLeadDetail from '@salesforce/apex/LeadConsoleController.getLeadDetail';
import globalSearch from '@salesforce/apex/LeadConsoleController.globalSearch';

const STATUS_OPTIONS = [
    { label: 'All statuses', value: 'All' },
    { label: 'New', value: 'New' },
    { label: 'Working - Contacted', value: 'Working - Contacted' },
    { label: 'Nurturing', value: 'Nurturing' },
    { label: 'Qualified', value: 'Qualified' },
    { label: 'Unqualified', value: 'Unqualified' }
];

const CLASSIFICATION_OPTIONS = [
    { label: 'All AI classes', value: 'All' },
    { label: 'Hot', value: 'Hot' },
    { label: 'Warm', value: 'Warm' },
    { label: 'Cold', value: 'Cold' },
    { label: 'Unscored', value: 'Unscored' }
];

export default class LeadConsole extends NavigationMixin(LightningElement) {
    leads = [];
    error;
    isLoading = true;

    searchInput = '';
    searchTerm = '';
    statusFilter = 'All';
    classificationFilter = 'All';
    onlyMine = false;

    selectedLeadId;
    selectedLead;
    detail;
    detailError;
    isDetailLoading = false;

    globalTerm = '';
    globalResults = [];
    isGlobalSearching = false;
    hasGlobalResults = false;

    debounceHandle;
    globalDebounceHandle;

    statusOptions = STATUS_OPTIONS;
    classificationOptions = CLASSIFICATION_OPTIONS;

    @wire(getLeads, {
        searchTerm: '$searchTerm',
        statusFilter: '$statusFilter',
        classificationFilter: '$classificationFilter',
        onlyMine: '$onlyMine'
    })
    wiredLeads(result) {
        this.wiredLeadsResult = result;
        this.isLoading = false;
        if (result.data) {
            this.leads = result.data;
            this.error = undefined;
        } else if (result.error) {
            this.leads = [];
            this.error = this.reduceError(result.error);
        }
    }

    get decoratedLeads() {
        return this.leads.map((lead) => {
            const probability = lead.AI_Score__c == null ? 0 : Number(lead.AI_Score__c);
            const hasScore = lead.AI_Score__c != null;
            return {
                ...lead,
                ownerName: lead.Owner ? lead.Owner.Name : 'Unassigned',
                probability,
                probabilityText: hasScore ? `${probability.toFixed(1)}%` : 'Not scored',
                probabilityWidth: `width: ${Math.max(0, Math.min(100, probability))}%`,
                barClass: hasScore ? 'score-track' : 'score-track score-track_empty',
                classificationLabel: lead.AI_Classification__c || 'Unscored',
                classificationClass: this.classificationClass(lead.AI_Classification__c),
                statusClass: this.statusClass(lead.Status),
                lastScoredText: lead.AI_Last_Scored__c
                    ? new Date(lead.AI_Last_Scored__c).toLocaleDateString()
                    : '—',
                sourceLabel: lead.AI_Score_Source__c || '—',
                rowClass: lead.Id === this.selectedLeadId ? 'isSelected' : ''
            };
        });
    }

    get leadCountLabel() {
        const count = this.leads.length;
        return count === 1 ? '1 lead' : `${count} leads`;
    }

    get hasLeads() {
        return this.leads.length > 0;
    }

    get showDetail() {
        return this.selectedLeadId != null;
    }

    get followUps() {
        const rows = this.detail && this.detail.followUps ? this.detail.followUps : [];
        return rows.map((row) => ({
            ...row,
            statusClass: row.Status__c === 'Completed' ? 'pill pill_success' : 'pill pill_warning'
        }));
    }

    get hasFollowUps() {
        return this.followUps.length > 0;
    }

    get globalResultList() {
        return this.globalResults.map((result, index) => ({
            ...result,
            key: `${result.type}-${result.id}-${index}`,
            typeClass: this.searchTypeClass(result.type)
        }));
    }

    classificationClass(value) {
        if (value === 'Hot') {
            return 'pill pill_hot';
        }
        if (value === 'Warm') {
            return 'pill pill_warm';
        }
        if (value === 'Cold') {
            return 'pill pill_cold';
        }
        return 'pill pill_neutral';
    }

    statusClass(value) {
        if (value === 'Qualified') {
            return 'pill pill_success';
        }
        if (value === 'Unqualified') {
            return 'pill pill_danger';
        }
        if (value === 'Working - Contacted') {
            return 'pill pill_info';
        }
        return 'pill pill_neutral';
    }

    searchTypeClass(type) {
        return `search-result__type search-result__type_${(type || 'other').toLowerCase()}`;
    }

    handleSearchInput(event) {
        this.searchInput = event.target.value;
        window.clearTimeout(this.debounceHandle);
        this.debounceHandle = window.setTimeout(() => {
            this.searchTerm = this.searchInput.trim();
        }, 350);
    }

    handleStatusChange(event) {
        this.statusFilter = event.detail.value;
    }

    handleClassificationChange(event) {
        this.classificationFilter = event.detail.value;
    }

    handleMineChange(event) {
        this.onlyMine = event.target.checked;
    }

    async handleRefresh() {
        this.isLoading = true;
        try {
            await refreshApex(this.wiredLeadsResult);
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

    handleRowSelect(event) {
        const leadId = event.currentTarget.dataset.id;
        this.selectedLeadId = leadId;
        this.selectedLead = event.currentTarget.dataset.name;
        this.loadDetail(leadId);
    }

    async loadDetail(leadId) {
        this.isDetailLoading = true;
        this.detailError = undefined;
        try {
            this.detail = await getLeadDetail({ leadId });
        } catch (error) {
            this.detail = undefined;
            this.detailError = this.reduceError(error);
        } finally {
            this.isDetailLoading = false;
        }
    }

    async handleScored() {
        await refreshApex(this.wiredLeadsResult);
        if (this.selectedLeadId) {
            await this.loadDetail(this.selectedLeadId);
        }
    }

    handleOpenRecord(event) {
        const recordId = event.currentTarget.dataset.id;
        const objectApiName = event.currentTarget.dataset.object || 'Lead';
        this[NavigationMixin.Navigate]({
            type: 'standard__recordPage',
            attributes: {
                recordId,
                objectApiName,
                actionName: 'view'
            }
        });
    }

    handleCloseDetail() {
        this.selectedLeadId = undefined;
        this.selectedLead = undefined;
        this.detail = undefined;
        this.detailError = undefined;
    }

    handleGlobalInput(event) {
        this.globalTerm = event.target.value;
        window.clearTimeout(this.globalDebounceHandle);
        if (this.globalTerm.trim().length < 2) {
            this.globalResults = [];
            this.hasGlobalResults = false;
            return;
        }
        this.globalDebounceHandle = window.setTimeout(() => {
            this.runGlobalSearch(this.globalTerm.trim());
        }, 350);
    }

    async runGlobalSearch(term) {
        this.isGlobalSearching = true;
        try {
            const results = await globalSearch({ term });
            this.globalResults = results || [];
            this.hasGlobalResults = this.globalResults.length > 0;
        } catch (error) {
            this.globalResults = [];
            this.hasGlobalResults = false;
        } finally {
            this.isGlobalSearching = false;
        }
    }

    handleGlobalResult(event) {
        const recordId = event.currentTarget.dataset.id;
        const objectApiName = event.currentTarget.dataset.object;
        this.globalResults = [];
        this.hasGlobalResults = false;
        this.globalTerm = '';
        this[NavigationMixin.Navigate]({
            type: 'standard__recordPage',
            attributes: {
                recordId,
                objectApiName,
                actionName: 'view'
            }
        });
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
