angular.module('beamng.apps')
.directive('partTestApp', [function () {
  return {
    template: `
      <div style="padding:8px; font:15px/1.5 sans-serif; overflow:auto; width:100%; height:100%; box-sizing:border-box;">

        <!-- Top Buttons -->
        <div style="margin-bottom:6px; display:flex; flex-wrap:wrap; gap:6px;">
          <button ng-click="toggleDeep()">Deep Fix: {{useDeep ? 'ON' : 'OFF'}}</button>
          <button ng-click="toggleAggressive()">Aggressive: {{aggressiveFix ? 'ON' : 'OFF'}}</button>
          <button ng-click="toggleSafeReset()">Safe Reset: {{safeReset ? 'ON' : 'OFF'}}</button>
        </div>

        <!-- Second Row -->
        <div style="margin-bottom:8px; display:flex; flex-wrap:wrap; gap:6px;">
          <button ng-click="saveParts()">💾 Save</button>
          <button ng-click="loadParts()">📂 Load</button>
          <button ng-click="undoParts()">↩️ Undo</button>
          <button ng-click="refuel()">⛽ Refuel</button>
        </div>

        <!-- Search Bar -->
        <input type="text"
               ng-model="search.text"
               placeholder="Search parts..."
               style="width:100%; margin-bottom:8px; padding:4px; border-radius:4px; border:1px solid #555;" />

        <!-- Tree -->
        <div ng-if="tree">
          <part-node node="tree"
                     use-deep="useDeep"
                     aggressive-fix="aggressiveFix"
                     safe-reset="safeReset"
                     search="search"
                     part-names="partNames">
          </part-node>
        </div>

      </div>
    `,
    replace: true,
    restrict: 'EA',
    link: function(scope) {
      scope.tree = null;
      scope.partNames = null;
      scope.useDeep = true;
      scope.aggressiveFix = false;
      scope.safeReset = true;
      scope.search = {};

      function loadTree() {
        bngApi.engineLua('extensions.load("partRepairMenu")');
        bngApi.engineLua(
          'core_vehicle_manager.getVehicleData(be:getPlayerVehicle(0):getID())',
          function (data) {
            scope.$applyAsync(() => {
              if (!data || !data.config || !data.vdata) return;
              scope.tree = data.config.partsTree;
              scope.partNames = data.vdata.activePartsData;

              function collapseNodes(node) {
                node.collapsed = true;
                if (node.children) Object.values(node.children).forEach(collapseNodes);
              }
              collapseNodes(scope.tree);
            });
          }
        );
      }

      loadTree();

      scope.$on('RepairVehicleChange', function () {
        loadTree();
        if(scope.search) scope.search.text = '';
      });
      scope.$on('VehicleChange', function () {
        loadTree();
        if(scope.search) scope.search.text = '';
      });

      scope.toggleDeep = () => scope.useDeep = !scope.useDeep;
      scope.toggleAggressive = () => scope.aggressiveFix = !scope.aggressiveFix;
      scope.toggleSafeReset = () => scope.safeReset = !scope.safeReset;

      scope.saveParts = () => bngApi.activeObjectLua('extensions.partrepair.save()');
      scope.loadParts = () => {
        const safeResetArg = scope.safeReset ? "true" : "false";
        bngApi.activeObjectLua(`extensions.partrepair.load(nil, ${safeResetArg})`);
      };
      scope.undoParts = () => bngApi.activeObjectLua('extensions.partrepair.undo()');
      scope.refuel = () => bngApi.activeObjectLua('extensions.partrepair.refuel()');
    }
  };
}])

.directive('partNode', function() {
  return {
    scope: {
      node: '=',
      useDeep: '=',
      aggressiveFix: '=',
      safeReset: '=',
      search: '=',
      partNames: '='
    },
    template: `
      <div ng-if="shouldShowNode(node)" style="margin-left:12px;">

        <!-- Row -->
        <div ng-if="node.children || partNames[node.chosenPartName]" style="white-space:nowrap; display:flex; align-items:center;">
          
          <!-- Square Arrow Button -->
          <button ng-if="node.children"
                  ng-click="toggle(); $event.stopPropagation();"
                  style="
                    width:20px;
                    height:20px;
                    display:flex;
                    align-items:center;
                    justify-content:center;
                    font-size:14px;
                    line-height:1;
                    margin-right:2px;
                    cursor:pointer;
                    background-color:#eee;
                    border:1px solid #555;
                    border-radius:4px;
                    padding:0;
                  ">
            {{ collapsed ? '▶' : '▼' }}
          </button>

          <!-- Placeholder for alignment if no children -->
          <span ng-if="!node.children" style="display:inline-block; width:20px; margin-right:2px;"></span>

          <!-- Part Button -->
          <button ng-if="partNames[node.chosenPartName]"
                  style="font-size:14px; margin:2px;"
                  ng-click="$event.stopPropagation(); fixPart(node.id);">
            {{partNames[node.chosenPartName].information.name || node.chosenPartName || node.id}}
          </button>
        </div>

        <!-- Children -->
        <div ng-if="node.children && !collapsed" style="margin-left:12px;">
          <part-node ng-repeat="(key, child) in node.children"
                     node="child"
                     use-deep="useDeep"
                     aggressive-fix="aggressiveFix"
                     safe-reset="safeReset"
                     search="search"
                     part-names="partNames">
          </part-node>
        </div>

      </div>
    `,
    link: function(scope) {
      scope.collapsed = true;

      scope.toggle = function() {
        if(scope.node.children) {
          scope.collapsed = !scope.collapsed;
          if(scope.search) scope.search.text = '';
        }
      };

      scope.fixPart = function(partName) {
        if(!partName) return;
        const deepArg = scope.useDeep ? "'deep'" : "''";
        const aggressiveArg = scope.aggressiveFix ? "true" : "false";
        const safeResetArg = scope.safeReset ? "true" : "false";
        const luaCode = `extensions.partrepair.fixPart({'${partName}'}, ${deepArg}, ${aggressiveArg}, ${safeResetArg})`;
        bngApi.activeObjectLua(luaCode);
      };

      scope.shouldShowNode = function(node) {
        const hasPart = !!scope.partNames[node.chosenPartName];
        const hasChildren = !!node.children;
        if(!hasPart && !hasChildren) return false;

        const term = (scope.search?.text || '').toLowerCase();
        const name = (scope.partNames[node.chosenPartName]?.information?.name || '').toLowerCase();
        const id = (node.id || '').toLowerCase();

        if(term) {
          const matches = name.includes(term) || id.includes(term);
          if(matches) scope.collapsed = false;
          if(matches) return true;
          if(hasChildren)
            return Object.values(node.children).some(child => scope.shouldShowNode(child));
          return false;
        }

        return true;
      };
    }
  };
});
